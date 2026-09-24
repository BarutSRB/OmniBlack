import Testing
import Foundation
import CoreGraphics
import QuartzCore
import OmniBridge
@testable import OmniCore

// =============================================================================
// MARK: - Empirical Challenger Suite: R4 Focus Border & Natural Gestures
// =============================================================================

@Suite("OmniCore Challenger: R4 Focus Border Anchoring & Natural Gesture Motion", .serialized)
struct FocusBorderAndGestureAdversarialTests: Sendable {

    private final class Box<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var _val: T
        init(_ value: T) { self._val = value }
        func set(_ newValue: T) {
            lock.lock()
            defer { lock.unlock() }
            _val = newValue
        }
        func get() -> T {
            lock.lock()
            defer { lock.unlock() }
            return _val
        }
    }

    private final class ArrayBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var _val: [T] = []
        init() {}
        func append(_ element: T) {
            lock.lock()
            defer { lock.unlock() }
            _val.append(element)
        }
        func get() -> [T] {
            lock.lock()
            defer { lock.unlock() }
            return _val
        }
        func clear() {
            lock.lock()
            defer { lock.unlock() }
            _val.removeAll()
        }
    }

    // =========================================================================
    // MARK: - 1. Focus Border Continuous Tracking Throughout Animations
    // =========================================================================

    @Test("Focus Border: Active border coordinates continuously follow target visual bounds without flying to (0, 0)")
    func testFocusBorderContinuouslyAnchoredDuringAnimation() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )

        let targetWID: UInt32 = 101
        let borderWID: UInt32 = 9001
        let rimWidth: CGFloat = 4.0
        let backingScale: CGFloat = 2.0

        let startRect = CGRect(x: 100, y: 150, width: 600, height: 400)
        let endRect = CGRect(x: 750, y: 350, width: 800, height: 550)

        // Resolve real border frame for the initial resting target frame
        let initialResolved = BorderGeometry.resolve(windowFrame: startRect, rimWidth: rimWidth, scale: backingScale)
        let borderRealFrame = initialResolved.surfaceFrame
        let clearance = initialResolved.clearance

        let borderInfo = ActiveBorderTrackInfo(
            targetWindowID: targetWID,
            borderWindowID: borderWID,
            borderRealFrame: borderRealFrame,
            rimWidth: rimWidth,
            backingScale: backingScale
        )
        loop.setActiveBorder(borderInfo)

        loop.realFrameProvider = { wid in
            wid == targetWID ? startRect : nil
        }
        loop.physicalSizeProvider = { wid in
            wid == targetWID ? startRect.size : nil
        }

        let recordedCommits = ArrayBox<CompositorCommitRecord>()
        loop.onCommitBatch = { record in
            recordedCommits.append(record)
        }

        // Animate target window from startRect to endRect
        physics.animateWindow(
            wid: targetWID,
            from: startRect,
            to: endRect
        )

        // Step through the animation at 120Hz for 60 ticks (0.5s)
        let dt = 1.0 / 120.0
        for _ in 0..<60 {
            _ = loop.step(dt: dt)
        }

        let commits = recordedCommits.get()
        #expect(!commits.isEmpty, "Compositor loop must commit animation frames")

        for (tick, record) in commits.enumerated() {
            guard let targetVisual = record.presentedFrames[targetWID] else {
                Issue.record("Target window missing from presented frames at tick \(tick)")
                continue
            }
            guard let borderTx = record.borderTransform else {
                Issue.record("Border transform missing at tick \(tick)")
                continue
            }

            #expect(borderTx.wid == borderWID)
            let tx = borderTx.transform

            // Expected border visual frame
            let expectedResolved = BorderGeometry.resolve(
                windowFrame: targetVisual,
                rimWidth: rimWidth,
                scale: backingScale
            )
            let expectedBorderVisual = expectedResolved.surfaceFrame

            // Calculate expected relative transform
            let expectedDx = expectedBorderVisual.origin.x - borderRealFrame.origin.x
            let expectedDy = expectedBorderVisual.origin.y - borderRealFrame.origin.y
            let expectedSx = expectedBorderVisual.size.width / borderRealFrame.size.width
            let expectedSy = expectedBorderVisual.size.height / borderRealFrame.size.height

            // Invariant 1: Border transform translation must strictly match relative visual delta
            #expect(abs(tx.tx - expectedDx) < 1e-3, "Tick \(tick): border tx (\(tx.tx)) != expectedDx (\(expectedDx))")
            #expect(abs(tx.ty - expectedDy) < 1e-3, "Tick \(tick): border ty (\(tx.ty)) != expectedDy (\(expectedDy))")

            // Invariant 2: Border transform scale must match relative size ratio
            #expect(abs(tx.a - expectedSx) < 1e-3, "Tick \(tick): border scale a (\(tx.a)) != expectedSx (\(expectedSx))")
            #expect(abs(tx.d - expectedSy) < 1e-3, "Tick \(tick): border scale d (\(tx.d)) != expectedSy (\(expectedSy))")

            // Invariant 3: Border must NEVER fly away to (0, 0)
            // Under broken absolute semantics, tx would be -expectedBorderVisual.origin.x
            let absoluteTx = -expectedBorderVisual.origin.x
            if abs(expectedDx) > 1.0 {
                #expect(abs(tx.tx - absoluteTx) > 10.0, "Tick \(tick): border transform collapsed to broken absolute semantics!")
            }

            // Invariant 4: Border visual bounds must stay perfectly centered around targetVisual (within physical pixel snapping)
            let visualBorderOriginX = borderRealFrame.origin.x + tx.tx
            let visualBorderOriginY = borderRealFrame.origin.y + tx.ty
            #expect(abs(visualBorderOriginX - expectedBorderVisual.origin.x) < 1e-3)
            #expect(abs(visualBorderOriginY - expectedBorderVisual.origin.y) < 1e-3)
            let pixelThreshold = 0.5 / backingScale + 1e-3
            #expect(abs(visualBorderOriginX - (targetVisual.origin.x - clearance)) <= pixelThreshold)
            #expect(abs(visualBorderOriginY - (targetVisual.origin.y - clearance)) <= pixelThreshold)
        }
    }

    @Test("Focus Border: Border transform settles strictly to .identity when window rests at physical frame")
    func testFocusBorderRestingTransformIdentity() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )

        let targetWID: UInt32 = 202
        let borderWID: UInt32 = 9002
        let rimWidth: CGFloat = 3.0
        let backingScale: CGFloat = 2.0

        let rect = CGRect(x: 400, y: 250, width: 700, height: 450)
        let resolved = BorderGeometry.resolve(windowFrame: rect, rimWidth: rimWidth, scale: backingScale)
        let borderRealFrame = resolved.surfaceFrame

        let borderInfo = ActiveBorderTrackInfo(
            targetWindowID: targetWID,
            borderWindowID: borderWID,
            borderRealFrame: borderRealFrame,
            rimWidth: rimWidth,
            backingScale: backingScale
        )
        loop.setActiveBorder(borderInfo)

        loop.realFrameProvider = { wid in wid == targetWID ? rect : nil }
        loop.physicalSizeProvider = { wid in wid == targetWID ? rect.size : nil }

        let recordedCommits = ArrayBox<CompositorCommitRecord>()
        loop.onCommitBatch = { record in
            recordedCommits.append(record)
        }

        // Animate from slightly displaced origin (0.5 pt) to resting rect to trigger physics step
        physics.animateWindow(
            wid: targetWID,
            from: CGRect(x: 405, y: 255, width: 700, height: 450),
            to: rect
        )

        // Step until settled
        let dt = 1.0 / 120.0
        for _ in 0..<60 {
            _ = loop.step(dt: dt)
        }

        // Direct mathematical resting transform verification
        let restingTx = WindowVisualTransform(semantics: .relativeToFrame).visualTransform(
            visual: borderRealFrame,
            real: borderRealFrame,
            physicalSize: borderRealFrame.size
        )
        #expect(restingTx == .identity, "Direct resting border transform must strictly equal .identity")

        // Committed resting transform verification
        let commits = recordedCommits.get()
        #expect(!commits.isEmpty, "Commits must be recorded during settlement")
        if let lastCommit = commits.last, let borderTx = lastCommit.borderTransform {
            #expect(borderTx.wid == borderWID)
            let tx = borderTx.transform
            // At the final settled frames, tx should be within epsilon of identity
            #expect(abs(tx.tx) < 0.1, "Final resting border tx was \(tx.tx)")
            #expect(abs(tx.ty) < 0.1, "Final resting border ty was \(tx.ty)")
            #expect(abs(tx.a - 1.0) < 1e-3)
            #expect(abs(tx.d - 1.0) < 1e-3)
        }
    }

    @Test("Focus Border: Mid-animation un-focus or target window destruction safely clears border without crashes")
    func testFocusBorderInterruptedLifecycleMidAnimation() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )

        let targetWID: UInt32 = 303
        let borderWID: UInt32 = 9003
        let rect = CGRect(x: 200, y: 200, width: 500, height: 400)
        let resolved = BorderGeometry.resolve(windowFrame: rect, rimWidth: 3.0, scale: 2.0)

        loop.setActiveBorder(ActiveBorderTrackInfo(
            targetWindowID: targetWID,
            borderWindowID: borderWID,
            borderRealFrame: resolved.surfaceFrame,
            rimWidth: 3.0,
            backingScale: 2.0
        ))

        physics.animateWindow(
            wid: targetWID,
            from: rect,
            to: CGRect(x: 800, y: 200, width: 500, height: 400)
        )

        // Step 10 ticks
        for _ in 0..<10 { _ = loop.step(dt: 1.0 / 120.0) }

        // Clear active border mid-animation (e.g. active window closed or desktop clicked)
        loop.clearActiveBorder()

        // Step next 20 ticks
        for _ in 0..<20 {
            let frames = loop.step(dt: 1.0 / 120.0)
            #expect(!frames.isEmpty)
        }

        #expect(true, "Zero crashes when active border is removed mid-flight")
    }

    // =========================================================================
    // MARK: - 2. Natural Gesture Motion: 1:1 Ribbon & Workspace Finger Tracking
    // =========================================================================

    @Test("Ribbon Swipe: 1:1 Forward & Backward Finger Tracking Under Arbitrary Sequences")
    func testRibbonSwipe1to1FingerTracking() {
        let snappingPoints: [Double] = [0.0, 800.0, 1600.0, 2400.0]
        let coordinator = RibbonSwipeCoordinator(
            initialOffset: 800.0,
            activeColumn: 1,
            snappingPoints: snappingPoints,
            viewportWidth: 1920.0
        )

        coordinator.swipeBegan()
        #expect(coordinator.state == .tracking)
        #expect(coordinator.currentOffset == 800.0)

        // Feed a randomized sequence of micro-deltas (both positive and negative)
        // within safe interior bounds [200.0, 2200.0]
        let deltas: [Double] = [
            12.5, 25.0, 48.2, 5.1, -10.0, -32.4, -5.5, 100.0, -50.0, 75.3, -25.3
        ]

        var expectedOffset = 800.0
        for dx in deltas {
            coordinator.swipeChanged(deltaX: dx, velocityX: dx * 60.0)
            expectedOffset += dx
            #expect(
                abs(coordinator.currentOffset - expectedOffset) < 1e-6,
                "Delta \(dx) produced offset \(coordinator.currentOffset), expected \(expectedOffset)"
            )
        }

        // Explicit positive delta: content moves forward
        let beforePositive = coordinator.currentOffset
        coordinator.swipeChanged(deltaX: 120.0, velocityX: 300.0)
        #expect(abs(coordinator.currentOffset - (beforePositive + 120.0)) < 1e-6)
        #expect(coordinator.currentOffset > beforePositive, "Positive swipe delta must increase offset (move forward)")

        // Explicit negative delta: content moves backward
        let beforeNegative = coordinator.currentOffset
        coordinator.swipeChanged(deltaX: -150.0, velocityX: -350.0)
        #expect(abs(coordinator.currentOffset - (beforeNegative - 150.0)) < 1e-6)
        #expect(coordinator.currentOffset < beforeNegative, "Negative swipe delta must decrease offset (move backward)")
    }

    @Test("Workspace Swipe: 1:1 Finger Tracking Displaces Compositor Frames & Commits Positive Matrix Delta")
    func testWorkspaceSwipeDisplacementDirectionAndMatrixCommit() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let workspace = WorkspaceSwipeCoordinator(
            initialWorkspace: 2,
            minWorkspace: 1,
            maxWorkspace: 5,
            displayWidth: 1920.0
        )
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics,
            workspaceCoordinator: workspace
        )

        let wid: UInt32 = 55
        let physicalRect = CGRect(x: 200, y: 150, width: 800, height: 600)
        loop.realFrameProvider = { id in id == wid ? physicalRect : nil }
        loop.activeWindowsProvider = { [wid: physicalRect] }

        let recordedCommits = ArrayBox<CompositorCommitRecord>()
        loop.onCommitBatch = { record in
            recordedCommits.append(record)
        }

        // Test 1: Positive swipe delta (swiping right toward previous workspace)
        workspace.swipeBegan()
        workspace.swipeChanged(deltaX: 250.0, velocityX: 300.0)

        _ = loop.step(dt: 1.0 / 120.0)

        guard let commit1 = recordedCommits.get().last else {
            Issue.record("No commit batch recorded")
            return
        }

        let visual1 = commit1.presentedFrames[wid]!
        #expect(visual1.origin.x == physicalRect.origin.x + 250.0, "Window visual origin must displace right by +250")
        let tx1 = commit1.windowTransforms[wid]!
        #expect(abs(tx1.tx - 250.0) < 1e-3, "Committed tx must be +250.0 (natural direction), was \(tx1.tx)")
        #expect(abs(tx1.ty) < 1e-3)

        // Test 2: Negative swipe delta (swiping left toward next workspace)
        workspace.swipeChanged(deltaX: -400.0, velocityX: -400.0) // net offset = 250 - 400 = -150

        _ = loop.step(dt: 1.0 / 120.0)

        guard let commit2 = recordedCommits.get().last else {
            Issue.record("No second commit batch recorded")
            return
        }

        let visual2 = commit2.presentedFrames[wid]!
        #expect(visual2.origin.x == physicalRect.origin.x - 150.0, "Window visual origin must displace left by -150")
        let tx2 = commit2.windowTransforms[wid]!
        #expect(abs(tx2.tx - (-150.0)) < 1e-3, "Committed tx must be -150.0, was \(tx2.tx)")
    }

    // =========================================================================
    // MARK: - 3. Workspace Swipe Transitions Settling (Zero Snap-Back Invariant)
    // =========================================================================

    @Test("Workspace Transition: Left swipe with flick velocity settles to next workspace without snapping back")
    func testWorkspaceTransitionSettlesToNextWorkspaceWithoutSnapBack() {
        let coordinator = WorkspaceSwipeCoordinator(
            initialWorkspace: 1,
            minWorkspace: 1,
            maxWorkspace: 4,
            displayWidth: 1920.0,
            flickVelocityThreshold: 150.0
        )

        let settledWS = Box<Int?>(nil)
        coordinator.onSettled = { ws in
            settledWS.set(ws)
        }

        coordinator.swipeBegan()
        // Swiping left by 200 pt (less than 50% displayWidth) but with flick velocity of -300 pt/s
        coordinator.swipeChanged(deltaX: -200.0, velocityX: -300.0)
        coordinator.swipeEnded(releaseVelocityX: -300.0)

        // Step simulation at 120Hz until spring settles
        let dt = 1.0 / 120.0
        var totalTime = 0.0
        var settled = false

        while totalTime < 2.0 {
            let res = coordinator.step(dt: dt)
            if res.isSettled {
                settled = true
                break
            }
            totalTime += dt
        }

        #expect(settled == true, "Workspace spring transition must settle within timeout")
        #expect(settledWS.get() == 2, "Transition must settle to Workspace 2")
        #expect(coordinator.activeWorkspace == 2, "Active workspace must be 2, NOT snapped back to 1")
        #expect(coordinator.currentOffset == 0.0, "Resting offset must be 0.0")
    }

    @Test("Workspace Transition: Right swipe past 50% threshold settles to previous workspace without snapping back")
    func testWorkspaceTransitionSettlesToPreviousWorkspaceWithoutSnapBack() {
        let coordinator = WorkspaceSwipeCoordinator(
            initialWorkspace: 3,
            minWorkspace: 1,
            maxWorkspace: 5,
            displayWidth: 1000.0
        )

        let settledWS = Box<Int?>(nil)
        coordinator.onSettled = { ws in
            settledWS.set(ws)
        }

        coordinator.swipeBegan()
        // Swiping right by +600 pt (exceeding 50% of displayWidth = 500)
        coordinator.swipeChanged(deltaX: 600.0, velocityX: 50.0)
        coordinator.swipeEnded(releaseVelocityX: 50.0)

        let dt = 1.0 / 120.0
        var totalTime = 0.0
        var settled = false

        while totalTime < 2.0 {
            let res = coordinator.step(dt: dt)
            if res.isSettled {
                settled = true
                break
            }
            totalTime += dt
        }

        #expect(settled == true)
        #expect(settledWS.get() == 2, "Transition must settle to Workspace 2")
        #expect(coordinator.activeWorkspace == 2, "Active workspace must be 2, NOT snapped back to 3")
        #expect(coordinator.currentOffset == 0.0)
    }

    @Test("Workspace Transition: Incomplete low-velocity swipe cleanly snaps back to current workspace")
    func testWorkspaceTransitionIncompleteSwipeSnapsBack() {
        let coordinator = WorkspaceSwipeCoordinator(
            initialWorkspace: 2,
            minWorkspace: 1,
            maxWorkspace: 5,
            displayWidth: 1000.0
        )

        let settledWS = Box<Int?>(nil)
        coordinator.onSettled = { ws in
            settledWS.set(ws)
        }

        coordinator.swipeBegan()
        // Swiping only +100 pt (10% of displayWidth) with zero velocity
        coordinator.swipeChanged(deltaX: 100.0, velocityX: 0.0)
        coordinator.swipeEnded(releaseVelocityX: 0.0)

        let dt = 1.0 / 120.0
        var totalTime = 0.0

        while totalTime < 2.0 {
            let res = coordinator.step(dt: dt)
            if res.isSettled { break }
            totalTime += dt
        }

        #expect(settledWS.get() == 2, "Incomplete swipe must settle back on current workspace 2")
        #expect(coordinator.activeWorkspace == 2)
        #expect(coordinator.currentOffset == 0.0)
    }

    @Test("Workspace Transition: In-flight settling animation can be interrupted (catch-and-drag) without jump")
    func testWorkspaceTransitionInterruptedCatchAndDrag() {
        let coordinator = WorkspaceSwipeCoordinator(
            initialWorkspace: 1,
            minWorkspace: 1,
            maxWorkspace: 4,
            displayWidth: 1000.0
        )

        coordinator.swipeBegan()
        coordinator.swipeChanged(deltaX: -700.0, velocityX: -500.0)
        coordinator.swipeEnded(releaseVelocityX: -500.0)

        // Step 10 ticks (let spring transition begin moving toward target -1000)
        for _ in 0..<10 {
            _ = coordinator.step(dt: 1.0 / 120.0)
        }

        let midOffset = coordinator.currentOffset
        #expect(midOffset < -700.0, "Spring must be moving left toward -1000")

        // User places fingers back down to catch and reverse direction
        coordinator.swipeBegan()
        #expect(abs(coordinator.currentOffset - midOffset) < 1e-4, "Catch-and-drag offset must match interrupted offset exactly")

        // Drag right by +300 points
        coordinator.swipeChanged(deltaX: 300.0, velocityX: 200.0)
        #expect(abs(coordinator.currentOffset - (midOffset + 300.0)) < 1e-4, "Displacement must continue smoothly from catch point")
    }
}
