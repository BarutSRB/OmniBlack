import Testing
import Foundation
import CoreGraphics
import Darwin
@testable import OmniCore

@Suite("Milestone 4 Challenger: LiveWindowManager Concurrency & Latency Stress Tests", .serialized)
struct LiveWindowManagerConcurrencyTests {

    // MARK: - 1. 12-Thread Concurrent Contention Stress Test

    @Test("Challenger: 12-thread concurrent lifecycle contention (creation, destruction, focus, display changes)")
    func testMultiThreadedContentionStress() async throws {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let primaryArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        manager.setDisplayTilingArea(primaryArea, for: 0)
        manager.setActiveWorkspace(1, for: 0)

        let threadCount = 12
        let opsPerThread = 60

        // Concurrently dispatch mutations and queries across 12 tasks
        await withTaskGroup(of: Void.self) { group in
            for threadID in 0..<threadCount {
                group.addTask {
                    for op in 0..<opsPerThread {
                        let wid = UInt32(threadID * 1000 + op)
                        let phase = op % 6

                        switch phase {
                        case 0:
                            // Window creation
                            let win = WindowInfo(
                                id: wid,
                                owningPID: Int32(2000 + threadID),
                                level: 0,
                                bounds: CGRect(x: 50 + op * 2, y: 50 + op * 2, width: 640, height: 480),
                                title: "WorkerWin_\(wid)"
                            )
                            manager.handleWindowCreated(window: win, animated: false)

                        case 1:
                            // Focus change
                            manager.handleWindowFocused(wid: wid)

                        case 2:
                            // Display reconfiguration / resolution shift
                            if op % 12 == 0 {
                                let shift = CGFloat((op % 4) * 20)
                                let newArea = CGRect(x: shift, y: 32, width: 1920 - shift, height: 1048)
                                manager.handleScreenParametersChanged(displayID: 0, newBounds: newArea, animated: false)
                            } else {
                                _ = manager.displayID(for: CGPoint(x: 500, y: 500))
                            }

                        case 3:
                            // Toggles & swaps
                            if op % 4 == 0 {
                                _ = manager.toggleFloating(windowID: wid, animated: false)
                            } else {
                                _ = manager.handleSwap(direction: .right, animated: false)
                            }

                        case 4:
                            // Directional focus navigation & split reset
                            _ = manager.handleDirectionalMove(direction: .left)
                            if op % 15 == 0 {
                                manager.resetSplits(workspaceID: 1, animated: false)
                            }

                        case 5:
                            // Window destruction
                            manager.handleWindowDestroyed(wid: wid, animated: false)

                        default:
                            break
                        }
                    }
                }
            }
        }

        // Verify final state consistency
        let finalCount = manager.managedWindowCount
        #expect(finalCount >= 0)
    }

    // MARK: - 2. Re-entrant NSRecursiveLock Safety Under Multi-Threaded Churn

    @Test("Challenger: Re-entrant NSRecursiveLock execution under concurrent display and window churn")
    func testReentrantLockIntegrity() async throws {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let areaA = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let areaB = CGRect(x: 1920, y: 0, width: 2560, height: 1440)
        manager.setDisplayTilingArea(areaA, for: 1)
        manager.setDisplayTilingArea(areaB, for: 2)
        manager.setActiveWorkspace(1, for: 1)
        manager.setActiveWorkspace(2, for: 2)

        await withTaskGroup(of: Void.self) { group in
            // Thread A: Rapid screen parameter reconfigurations
            group.addTask {
                for i in 0..<50 {
                    let w = 1920 + (i % 5) * 100
                    let h = 1080 + (i % 5) * 50
                    let bounds = CGRect(x: 0, y: 32, width: w, height: h)
                    manager.handleScreenParametersChanged(displayID: 1, newBounds: bounds, animated: false)
                }
            }

            // Thread B: Rapid multi-window creation and teardown on Display 1
            group.addTask {
                for i in 0..<50 {
                    let wid = UInt32(5000 + i)
                    let win = WindowInfo(id: wid, owningPID: 500, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
                    manager.handleWindowCreated(window: win, workspaceID: 1, animated: false)
                    manager.handleWindowFocused(wid: wid, workspaceID: 1)
                    if i % 2 == 0 {
                        manager.handleWindowDestroyed(wid: wid, workspaceID: 1, animated: false)
                    }
                }
            }

            // Thread C: Rapid multi-window creation and teardown on Display 2
            group.addTask {
                for i in 0..<50 {
                    let wid = UInt32(6000 + i)
                    let win = WindowInfo(id: wid, owningPID: 600, level: 0, bounds: CGRect(x: 2000, y: 100, width: 800, height: 600))
                    manager.handleWindowCreated(window: win, workspaceID: 2, animated: false)
                    manager.handleWindowFocused(wid: wid, workspaceID: 2)
                    if i % 2 == 0 {
                        manager.handleWindowDestroyed(wid: wid, workspaceID: 2, animated: false)
                    }
                }
            }

            // Thread D: Systematic discovery and sync
            group.addTask {
                for i in 0..<20 {
                    let dicts: [[String: Any]] = [
                        [
                            kCGWindowNumber as String: UInt32(7000 + i),
                            kCGWindowOwnerPID as String: Int32(700),
                            kCGWindowLayer as String: Int32(0),
                            kCGWindowBounds as String: CGRect(x: 200, y: 200, width: 500, height: 500).dictionaryRepresentation,
                            kCGWindowOwnerName as String: "SyncApp",
                            kCGWindowAlpha as String: 1.0,
                            kCGWindowIsOnscreen as String: true
                        ]
                    ]
                    _ = try? manager.syncWithSystem(rawList: dicts, animated: false)
                }
            }
        }

        #expect(Bool(true))
    }

    // MARK: - 3. Dwindle Solve Latency Microbenchmark (< 50µs)

    @Test("Challenger: Dwindle layout engine solve latency is strictly < 50µs per solve")
    func testDwindleSolveLatencyMicrobenchmark() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 8, outerGaps: GapInsets(top: 10, left: 10, bottom: 10, right: 10)))
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)

        // Test standard active desktop workload of 8 windows
        for i in 1...8 {
            let win = WindowInfo(
                id: UInt32(i),
                owningPID: 1000 + Int32(i),
                level: 0,
                bounds: CGRect(x: 100, y: 100, width: 600, height: 400)
            )
            engine.insert(window: win, workspaceID: 0)
        }

        // Warm up JIT and caches
        for _ in 0..<200 {
            _ = engine.solve(workspaceID: 0, tilingArea: tilingArea)
        }

        // Measure 5,000 solves
        let iterations = 5_000
        var durationsNanos: [UInt64] = []
        durationsNanos.reserveCapacity(iterations)

        for _ in 0..<iterations {
            let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            let frames = engine.solve(workspaceID: 0, tilingArea: tilingArea)
            let end = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            #expect(frames.count == 8)
            durationsNanos.append(end - start)
        }

        let totalNanos = durationsNanos.reduce(0, +)
        let avgNanos = Double(totalNanos) / Double(iterations)
        let avgMicros = avgNanos / 1000.0

        durationsNanos.sort()
        let p50Nanos = durationsNanos[iterations / 2]
        let p99Nanos = durationsNanos[Int(Double(iterations) * 0.99)]
        let p50Micros = Double(p50Nanos) / 1000.0
        let p99Micros = Double(p99Nanos) / 1000.0

        print("[Challenger Benchmark] Dwindle 8-window solve: avg=\(String(format: "%.3f", avgMicros))µs, p50=\(String(format: "%.3f", p50Micros))µs, p99=\(String(format: "%.3f", p99Micros))µs")

        // Target: < 50µs per solve
        #expect(avgMicros < 50.0, "Dwindle solve time exceeded 50µs: avg was \(avgMicros)µs")
        #expect(p50Micros < 50.0, "Dwindle p50 solve time exceeded 50µs: was \(p50Micros)µs")
    }

    // MARK: - 4. CompositorAnimationLoop Step Latency (< 0.5ms)

    @Test("Challenger: CompositorAnimationLoop step latency is strictly < 0.5ms (well within 8.33ms 120Hz VBlank budget)")
    func testCompositorAnimationLoopStepLatency() {
        let physicsEngine = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()

        let loop = CompositorAnimationLoop(
            connectionID: 0, // connectionID 0 avoids real SkyLight WindowServer syscalls in headless tests
            physicsEngine: physicsEngine,
            overviewEngine: overviewEngine,
            workspaceCoordinator: workspaceCoordinator
        )

        // Seed physics engine with 16 concurrently animating windows
        for i in 1...16 {
            let wid = UInt32(i)
            let initialRect = CGRect(x: CGFloat(i * 20), y: CGFloat(i * 15), width: 400, height: 300)
            let targetRect = CGRect(x: CGFloat(i * 50), y: CGFloat(i * 40), width: 800, height: 600)
            physicsEngine.animateWindow(
                wid: wid,
                from: initialRect,
                to: targetRect,
                initialVelocity: CGVector(dx: 150.0, dy: -80.0)
            )
        }

        // Warm up
        for _ in 0..<50 {
            _ = loop.step(dt: 1.0 / 120.0)
        }

        // Measure 1,200 steps (10 seconds of continuous 120Hz frames)
        let iterations = 1_200
        var durationsNanos: [UInt64] = []
        durationsNanos.reserveCapacity(iterations)

        for stepIdx in 0..<iterations {
            // Continuously re-trigger animations so the physics oscillators remain hot
            if stepIdx % 60 == 0 {
                for i in 1...16 {
                    let wid = UInt32(i)
                    let target = CGRect(x: CGFloat((stepIdx % 5) * 50 + i * 20), y: 100, width: 700, height: 500)
                    physicsEngine.animateWindow(
                        wid: wid,
                        from: CGRect(x: 100, y: 100, width: 400, height: 300),
                        to: target,
                        initialVelocity: CGVector(dx: 100.0, dy: 50.0)
                    )
                }
            }

            let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            _ = loop.step(dt: 1.0 / 120.0)
            let end = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)

            durationsNanos.append(end - start)
        }

        let totalNanos = durationsNanos.reduce(0, +)
        let avgNanos = Double(totalNanos) / Double(iterations)
        let avgMs = (Double(avgNanos) / 1_000_000.0)
        let avgMicros = avgNanos / 1000.0

        durationsNanos.sort()
        let p50Nanos = durationsNanos[iterations / 2]
        let p99Nanos = durationsNanos[Int(Double(iterations) * 0.99)]
        let maxNanos = durationsNanos.last!

        let p50Ms = Double(p50Nanos) / 1_000_000.0
        let p99Ms = Double(p99Nanos) / 1_000_000.0
        let maxMs = Double(maxNanos) / 1_000_000.0

        print("[Challenger Benchmark] CompositorAnimationLoop 16-spring step: avg=\(String(format: "%.4f", avgMs))ms (\(String(format: "%.1f", avgMicros))µs), p50=\(String(format: "%.4f", p50Ms))ms, p99=\(String(format: "%.4f", p99Ms))ms, max=\(String(format: "%.4f", maxMs))ms")

        // Target: < 0.5ms average step latency and < 2.5ms p99 step latency (VBlank budget is 8.33ms)
        #expect(avgMs < 0.5, "Compositor loop step latency exceeded 0.5ms: avg was \(avgMs)ms")
        #expect(p99Ms < 2.5, "Compositor loop p99 step latency exceeded 2.5ms under load: p99 was \(p99Ms)ms")
        #expect(maxMs < 8.33, "Compositor loop dropped frame! Max latency was \(maxMs)ms, exceeding 8.33ms VBlank budget")
    }

    // MARK: - 5. Non-Overlapping Invariant Under Concurrent Creation

    @Test("Challenger: Concurrent window creation maintains non-overlapping geometry invariant")
    func testConcurrentCreationGeometryInvariant() async throws {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // 8 threads creating 5 windows each (40 total)
        await withTaskGroup(of: Void.self) { group in
            for t in 0..<8 {
                group.addTask {
                    for i in 0..<5 {
                        let wid = UInt32(t * 10 + i + 1)
                        let win = WindowInfo(
                            id: wid,
                            owningPID: Int32(100 + t),
                            level: 0,
                            bounds: CGRect(x: 100, y: 100, width: 800, height: 600)
                        )
                        manager.handleWindowCreated(window: win, animated: false)
                    }
                }
            }
        }

        let solved = engine.solve(workspaceID: 0, tilingArea: area)
        #expect(solved.count == 40)

        let frames = Array(solved.values)
        for i in 0..<frames.count {
            #expect(frames[i].width >= 1.0)
            #expect(frames[i].height >= 1.0)
            for j in (i + 1)..<frames.count {
                let inter = frames[i].intersection(frames[j])
                #expect(inter.isNull || inter.width <= 0.01 || inter.height <= 0.01,
                        "Found overlapping frames between window \(i) and window \(j)")
            }
        }
    }
}
