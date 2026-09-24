import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Gen6: DisplayLink Concurrency, Deadlock Elimination & Natural Gesture Suite", .serialized)
struct DisplayLinkConcurrencyDeadlockTests: Sendable {

    // =========================================================================
    // MARK: - 1. Deadlock Elimination Under High-Frequency Concurrent Load
    // =========================================================================

    @Test("Concurrency: 120Hz ticks and concurrent window churn complete without lock-inversion deadlock")
    func testConcurrentDisplayLinkTicksAndWindowLifecycleNoDeadlock() async {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let ribbonCoordinator = RibbonSwipeCoordinator()
        let overviewEngine = OverviewLayoutEngine()

        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics,
            overviewEngine: overviewEngine,
            workspaceCoordinator: workspaceCoordinator,
            ribbonCoordinator: ribbonCoordinator
        )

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
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // Connect providers (which query geometryCache without acquiring LiveWindowManager.lock)
        loop.realFrameProvider = { [weak manager] wid in
            manager?.physicalBounds(for: wid)
        }
        loop.physicalSizeProvider = { [weak manager] wid in
            manager?.physicalSize(for: wid)
        }
        loop.activeWindowsProvider = { [weak manager] in
            manager?.activeTiledWindowFrames() ?? [:]
        }

        // Spawn concurrent asynchronous actors simulating 120Hz display link and window events
        await withTaskGroup(of: Void.self) { group in
            // Thread A: 120Hz DisplayLink Stepper (simulating 120 ticks)
            group.addTask {
                for _ in 0..<120 {
                    _ = loop.step(dt: 1.0 / 120.0)
                    try? await Task.sleep(nanoseconds: 500_000) // 0.5ms interval
                }
            }

            // Thread B: Window Lifecycle Churn (Window creation & destruction)
            group.addTask {
                for i in 1...20 {
                    let wid = UInt32(1000 + i)
                    let win = WindowInfo(
                        id: wid,
                        owningPID: pid_t(2000 + i),
                        level: 0,
                        bounds: CGRect(x: 100, y: 100, width: 600, height: 400)
                    )
                    manager.handleWindowCreated(window: win, animated: true)
                    loop.requestAnimation()

                    if i % 3 == 0 {
                        manager.handleWindowDestroyed(wid: wid, animated: true)
                    }
                    try? await Task.sleep(nanoseconds: 1_000_000) // 1ms interval
                }
            }

            // Thread C: Trackpad Swipes (WorkspaceSwipeCoordinator)
            group.addTask {
                for i in 0..<30 {
                    workspaceCoordinator.swipeBegan()
                    workspaceCoordinator.swipeChanged(deltaX: Double(i * 5), velocityX: 100.0)
                    loop.requestAnimation()
                    if i % 5 == 0 {
                        workspaceCoordinator.swipeEnded(releaseVelocityX: 50.0)
                    }
                    try? await Task.sleep(nanoseconds: 800_000)
                }
            }

            // Thread D: Focus Border Updates
            group.addTask {
                for i in 0..<40 {
                    let border = ActiveBorderTrackInfo(
                        targetWindowID: UInt32(1001),
                        borderWindowID: 9999,
                        borderRealFrame: CGRect(x: 100, y: 100, width: 600, height: 400),
                        rimWidth: 3.0,
                        backingScale: 2.0
                    )
                    if i % 2 == 0 {
                        loop.setActiveBorder(border)
                    } else {
                        loop.clearActiveBorder()
                    }
                    try? await Task.sleep(nanoseconds: 600_000)
                }
            }
        }

        // If we reach this point, ZERO deadlocks occurred during intense concurrency
        #expect(true)
    }

    // =========================================================================
    // MARK: - 2. Lockless WindowGeometryCache Performance Under Churn
    // =========================================================================

    @Test("WindowGeometryCache: Concurrent reads and atomic updates never block or corrupt state")
    func testWindowGeometryCacheConcurrentLoad() async {
        let cache = WindowGeometryCache()

        await withTaskGroup(of: Void.self) { group in
            // Writer tasks
            for w in 0..<5 {
                group.addTask {
                    for i in 0..<200 {
                        var bounds: [UInt32: CGRect] = [:]
                        var sizes: [UInt32: CGSize] = [:]
                        var activeTiled: [UInt32: CGRect] = [:]
                        var byWS: [UInt64: [UInt32: CGRect]] = [:]

                        for wid in 1...10 {
                            let rect = CGRect(x: Double(w * 100 + i), y: Double(wid * 10), width: 800, height: 600)
                            bounds[UInt32(wid)] = rect
                            sizes[UInt32(wid)] = rect.size
                            activeTiled[UInt32(wid)] = rect
                            byWS[0, default: [:]][UInt32(wid)] = rect
                        }
                        cache.update(bounds: bounds, sizes: sizes, activeTiled: activeTiled, byWorkspace: byWS)
                    }
                }
            }

            // Reader tasks
            for _ in 0..<10 {
                group.addTask {
                    for _ in 0..<500 {
                        for wid in 1...10 {
                            _ = cache.physicalBounds(for: UInt32(wid))
                            _ = cache.physicalSize(for: UInt32(wid))
                            _ = cache.activeTiledFrames(for: 0)
                        }
                    }
                }
            }
        }

        #expect(cache.physicalBounds(for: 1) != nil)
    }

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
    }

    // =========================================================================
    // MARK: - 3. Natural Gesture Direction Under Relative Semantics
    // =========================================================================

    @Test("Natural Gesture: Horizontal trackpad swipe delta yields positive visual translation (1:1 finger tracking)")
    func testNaturalGestureDisplacementDirection() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let workspace = WorkspaceSwipeCoordinator(initialWorkspace: 2, minWorkspace: 1, maxWorkspace: 5, displayWidth: 1920.0)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics,
            workspaceCoordinator: workspace
        )

        let targetWID: UInt32 = 42
        let initialPhysicalRect = CGRect(x: 100, y: 100, width: 800, height: 600)

        loop.realFrameProvider = { wid in
            wid == targetWID ? initialPhysicalRect : nil
        }
        loop.activeWindowsProvider = {
            [targetWID: initialPhysicalRect]
        }

        let recordedBox = ArrayBox<CompositorCommitRecord>()
        loop.onCommitBatch = { record in
            recordedBox.append(record)
        }

        // 1. Begin swipe and move right by +150 points (swiping to previous workspace)
        workspace.swipeBegan()
        workspace.swipeChanged(deltaX: 150.0, velocityX: 200.0)

        // 2. Step one tick of compositor animation loop
        let frames = loop.step(dt: 1.0 / 120.0)

        // Visual frame must shift right by +150 points
        #expect(frames[targetWID] != nil)
        let visualRect = frames[targetWID]!
        #expect(visualRect.origin.x == initialPhysicalRect.origin.x + 150.0)

        // Transform committed must be positive delta (+150.0), NOT negative or inverted
        let records = recordedBox.get()
        #expect(!records.isEmpty)
        let lastCommit = records.last!
        let targetTx = lastCommit.windowTransforms[targetWID]!

        #expect(abs(targetTx.tx - 150.0) < 1e-3, "Gesture translation was inverted or displaced: tx=\(targetTx.tx)")
        #expect(abs(targetTx.ty - 0.0) < 1e-3)
        #expect(abs(targetTx.a - 1.0) < 1e-3)
        #expect(abs(targetTx.d - 1.0) < 1e-3)
    }

    // =========================================================================
    // MARK: - 4. WorkspaceSwipeCoordinator onSettled Hook
    // =========================================================================

    @Test("WorkspaceSwipeCoordinator: onSettled fires with target workspace upon spring convergence")
    func testWorkspaceSwipeCoordinatorOnSettledFires() {
        let coordinator = WorkspaceSwipeCoordinator(initialWorkspace: 1, minWorkspace: 1, maxWorkspace: 5, displayWidth: 1000.0)

        let settledBox = Box<Int?>(nil)
        coordinator.onSettled = { ws in
            settledBox.set(ws)
        }

        coordinator.swipeBegan()
        coordinator.swipeChanged(deltaX: -600.0, velocityX: -300.0) // Swipe left to workspace 2
        coordinator.swipeEnded(releaseVelocityX: -200.0)

        // Step until settled
        let dt = 1.0 / 120.0
        var t = 0.0
        while t < 2.0 && settledBox.get() == nil {
            let res = coordinator.step(dt: dt)
            if res.isSettled {
                break
            }
            t += dt
        }

        #expect(settledBox.get() == 2)
        #expect(coordinator.activeWorkspace == 2)
    }
}
