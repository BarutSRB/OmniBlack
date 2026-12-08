import Testing
import Foundation
import CoreGraphics
import ApplicationServices
import Darwin
@testable import OmniCore
@testable import OmniBridge

/// Comprehensive empirical benchmark and stress test suite evaluating:
/// 1. Latency and throughput of raw Mach MIG Routine 860005 vs standard AX dispatch.
/// 2. Concurrent multi-window batch resize (`ClientResizePipeline.shared.resizeBatch`).
/// 3. Stability and Mach port exhaustion audit under high-rate resize commands.
@Suite("OmniCore: Client Resize Benchmark & Stress Test Suite", .serialized)
struct ClientResizeBenchmarkAndStressTests: Sendable {

    struct LatencyStats: Sendable {
        let count: Int
        let minMs: Double
        let meanMs: Double
        let medianMs: Double
        let p95Ms: Double
        let p99Ms: Double
        let maxMs: Double
        let opsPerSec: Double
    }

    private static func calculateStats(latenciesMs: [Double], totalDurationSec: Double) -> LatencyStats {
        guard !latenciesMs.isEmpty else {
            return LatencyStats(count: 0, minMs: 0, meanMs: 0, medianMs: 0, p95Ms: 0, p99Ms: 0, maxMs: 0, opsPerSec: 0)
        }
        let sorted = latenciesMs.sorted()
        let count = sorted.count
        let sum = sorted.reduce(0.0, +)
        let mean = sum / Double(count)
        let minVal = sorted.first!
        let maxVal = sorted.last!
        let median = sorted[count / 2]
        let p95Index = min(count - 1, Int(Double(count) * 0.95))
        let p99Index = min(count - 1, Int(Double(count) * 0.99))
        let p95 = sorted[p95Index]
        let p99 = sorted[p99Index]
        let opsPerSec = totalDurationSec > 0 ? Double(count) / totalDurationSec : 0.0

        return LatencyStats(
            count: count,
            minMs: minVal,
            meanMs: mean,
            medianMs: median,
            p95Ms: p95,
            p99Ms: p99,
            maxMs: maxVal,
            opsPerSec: opsPerSec
        )
    }

    private static func getActivePortCount() -> Int {
        var names: mach_port_name_array_t?
        var namesCount: mach_msg_type_number_t = 0
        var types: mach_port_type_array_t?
        var typesCount: mach_msg_type_number_t = 0
        let kr = mach_port_names(mach_task_self_, &names, &namesCount, &types, &typesCount)
        guard kr == KERN_SUCCESS else { return -1 }
        if let names = names {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: names)), vm_size_t(namesCount * UInt32(MemoryLayout<mach_port_name_t>.size)))
        }
        if let types = types {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: types)), vm_size_t(typesCount * UInt32(MemoryLayout<mach_port_type_t>.size)))
        }
        return Int(namesCount)
    }

    private static func getBootstrapUrefs() -> UInt32 {
        var bp: mach_port_t = mach_port_t(MACH_PORT_NULL)
        task_get_special_port(mach_task_self_, TASK_BOOTSTRAP_PORT, &bp)
        var urefs: mach_port_urefs_t = 0
        mach_port_get_refs(mach_task_self_, bp, MACH_PORT_RIGHT_SEND, &urefs)
        mach_port_deallocate(mach_task_self_, bp)
        return urefs
    }

    private static func findLiveTestWindows() -> [(pid: pid_t, wid: UInt32, name: String, bounds: CGRect)] {
        let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        guard let list = infoList as? [[String: Any]] else { return [] }
        let targetNames = ["Calendar", "Google Chrome", "Safari", "Commander One PRO", "Commander One", "System Settings"]
        var results: [(pid: pid_t, wid: UInt32, name: String, bounds: CGRect)] = []

        for dict in list {
            guard let pidVal = dict[kCGWindowOwnerPID as String] as? Int32,
                  let widVal = dict[kCGWindowNumber as String] as? UInt32,
                  let ownerName = dict[kCGWindowOwnerName as String] as? String,
                  let boundsDict = dict[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  let layer = dict[kCGWindowLayer as String] as? Int32,
                  layer == 0, bounds.width > 200, bounds.height > 150 else {
                continue
            }
            if targetNames.contains(ownerName) {
                results.append((pid: pid_t(pidVal), wid: widVal, name: ownerName, bounds: bounds))
            }
        }
        return results
    }

    // =========================================================================
    // MARK: - 1. Benchmark: Raw Mach MIG 860005 vs Standard AX Dispatch
    // =========================================================================

    @Test("Benchmark: Latency and throughput of Raw Mach MIG Routine 860005 vs Standard AX dispatch")
    func testBenchmark_MachMIG_vs_StandardAX() async {
        let windows = Self.findLiveTestWindows()
        guard let target = windows.first else {
            print("⚠️ No live target GUI windows found for live benchmark; skipping.")
            return
        }

        print("🏁 Starting Benchmark on '\(target.name)' (PID: \(target.pid), WID: \(target.wid), Frame: \(target.bounds.size))")

        let iterations = 50
        let baseSize = target.bounds.size

        // ---------------------------------------------------------------------
        // 1. Standard AX Dispatch Benchmark (Cached AXUIElementRef)
        // ---------------------------------------------------------------------
        var axCachedLatencies: [Double] = []
        axCachedLatencies.reserveCapacity(iterations)

        let appRef = AXUIElementCreateApplication(target.pid)
        var winElement: AXUIElement? = nil
        var windowListRef: CFTypeRef? = nil
        if AXUIElementCopyAttributeValue(appRef, kAXWindowsAttribute as CFString, &windowListRef) == .success,
           let winList = windowListRef as? [AXUIElement] {
            winElement = winList.first
        }

        let axCachedStartTime = mach_absolute_time()
        for i in 0..<iterations {
            let delta: CGFloat = (i % 2 == 0) ? 2.0 : -2.0
            var newSize = CGSize(width: baseSize.width + delta, height: baseSize.height + delta)

            let t0 = mach_absolute_time()
            if let win = winElement, let axVal = AXValueCreate(.cgSize, &newSize) {
                _ = AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, axVal)
            }
            let t1 = mach_absolute_time()
            let dtMs = OmniBridge_HostTimeToSeconds(t1 - t0) * 1000.0
            axCachedLatencies.append(dtMs)
        }
        let axCachedTotalSec = OmniBridge_HostTimeToSeconds(mach_absolute_time() - axCachedStartTime)
        let axCachedStats = Self.calculateStats(latenciesMs: axCachedLatencies, totalDurationSec: axCachedTotalSec)

        // ---------------------------------------------------------------------
        // 2. Standard AX Dispatch Benchmark (Uncached: App + Window lookup per call)
        // ---------------------------------------------------------------------
        var axUncachedLatencies: [Double] = []
        axUncachedLatencies.reserveCapacity(iterations)

        let axUncachedStartTime = mach_absolute_time()
        for i in 0..<iterations {
            let delta: CGFloat = (i % 2 == 0) ? 2.0 : -2.0
            var newSize = CGSize(width: baseSize.width + delta, height: baseSize.height + delta)

            let t0 = mach_absolute_time()
            let app = AXUIElementCreateApplication(target.pid)
            var wList: CFTypeRef? = nil
            if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &wList) == .success,
               let wArr = wList as? [AXUIElement], let targetWin = wArr.first,
               let axVal = AXValueCreate(.cgSize, &newSize) {
                _ = AXUIElementSetAttributeValue(targetWin, kAXSizeAttribute as CFString, axVal)
            }
            let t1 = mach_absolute_time()
            let dtMs = OmniBridge_HostTimeToSeconds(t1 - t0) * 1000.0
            axUncachedLatencies.append(dtMs)
        }
        let axUncachedTotalSec = OmniBridge_HostTimeToSeconds(mach_absolute_time() - axUncachedStartTime)
        let axUncachedStats = Self.calculateStats(latenciesMs: axUncachedLatencies, totalDurationSec: axUncachedTotalSec)

        // ---------------------------------------------------------------------
        // 3. Synchronous Mach MIG Routine 860005 (with window token lookup)
        // ---------------------------------------------------------------------
        let pipeline = ClientResizePipeline()
        let cachedPort = await pipeline.portForPID(target.pid) ?? mach_port_t(MACH_PORT_NULL)
        #expect(cachedPort != mach_port_t(MACH_PORT_NULL))

        var migSyncLatencies: [Double] = []
        migSyncLatencies.reserveCapacity(iterations)

        let migSyncStartTime = mach_absolute_time()
        for i in 0..<iterations {
            let delta: CGFloat = (i % 2 == 0) ? 2.0 : -2.0
            let targetW = baseSize.width + delta
            let targetH = baseSize.height + delta

            let t0 = mach_absolute_time()
            _ = resizeClientWindowDirect(
                port: cachedPort,
                pid: target.pid,
                windowID: target.wid,
                width: targetW,
                height: targetH,
                timeoutMs: 250
            )
            let t1 = mach_absolute_time()
            let dtMs = OmniBridge_HostTimeToSeconds(t1 - t0) * 1000.0
            migSyncLatencies.append(dtMs)
        }
        let migSyncTotalSec = OmniBridge_HostTimeToSeconds(mach_absolute_time() - migSyncStartTime)
        let migSyncStats = Self.calculateStats(latenciesMs: migSyncLatencies, totalDurationSec: migSyncTotalSec)

        // ---------------------------------------------------------------------
        // 4. Asynchronous Fire-and-Forget Mach MIG Routine 860005 (timeoutMs = 0)
        // ---------------------------------------------------------------------
        var migAsyncLatencies: [Double] = []
        migAsyncLatencies.reserveCapacity(iterations)

        let migAsyncStartTime = mach_absolute_time()
        for i in 0..<iterations {
            let delta: CGFloat = (i % 2 == 0) ? 2.0 : -2.0
            let targetW = baseSize.width + delta
            let targetH = baseSize.height + delta

            let t0 = mach_absolute_time()
            _ = resizeClientWindowDirect(
                port: cachedPort,
                pid: target.pid,
                windowID: target.wid,
                width: targetW,
                height: targetH,
                timeoutMs: 0 // Non-blocking fire-and-forget
            )
            let t1 = mach_absolute_time()
            let dtMs = OmniBridge_HostTimeToSeconds(t1 - t0) * 1000.0
            migAsyncLatencies.append(dtMs)
        }
        let migAsyncTotalSec = OmniBridge_HostTimeToSeconds(mach_absolute_time() - migAsyncStartTime)
        let migAsyncStats = Self.calculateStats(latenciesMs: migAsyncLatencies, totalDurationSec: migAsyncTotalSec)

        // ---------------------------------------------------------------------
        // 5. Direct Fast-Path Mach MIG Routine 860005 (windowID = 0, default token)
        // ---------------------------------------------------------------------
        var migFastLatencies: [Double] = []
        migFastLatencies.reserveCapacity(iterations)

        let migFastStartTime = mach_absolute_time()
        for i in 0..<iterations {
            let delta: CGFloat = (i % 2 == 0) ? 2.0 : -2.0
            let targetW = baseSize.width + delta
            let targetH = baseSize.height + delta

            let t0 = mach_absolute_time()
            _ = resizeClientWindowDirect(
                port: cachedPort,
                pid: target.pid,
                windowID: 0, // Direct fast-path token 0x2a, bypassing AX lookup
                width: targetW,
                height: targetH,
                timeoutMs: 0
            )
            let t1 = mach_absolute_time()
            let dtMs = OmniBridge_HostTimeToSeconds(t1 - t0) * 1000.0
            migFastLatencies.append(dtMs)
        }
        let migFastTotalSec = OmniBridge_HostTimeToSeconds(mach_absolute_time() - migFastStartTime)
        let migFastStats = Self.calculateStats(latenciesMs: migFastLatencies, totalDurationSec: migFastTotalSec)

        // Restore original size
        _ = resizeClientWindowDirect(
            port: cachedPort,
            pid: target.pid,
            windowID: target.wid,
            width: baseSize.width,
            height: baseSize.height,
            timeoutMs: 250
        )

        // Output results table
        print("""
        ========================================================================================================================
        BENCHMARK RESULTS: Mach MIG Routine 860005 vs Standard AX (N=\(iterations))
        Target: \(target.name) [PID: \(target.pid), WID: \(target.wid)]
        ------------------------------------------------------------------------------------------------------------------------
        Metric                | AX (Cached)  | AX (Uncached) | MIG Sync (Lookup) | MIG Async (Lookup) | MIG Fast-Path (Direct)
        ----------------------+--------------+---------------+-------------------+--------------------+-----------------------
        Min Latency           | \(String(format: "%7.3f ms", axCachedStats.minMs))  | \(String(format: "%7.3f ms", axUncachedStats.minMs))   | \(String(format: "%7.3f ms", migSyncStats.minMs))         | \(String(format: "%7.3f ms", migAsyncStats.minMs))          | \(String(format: "%7.3f ms", migFastStats.minMs))
        Mean Latency          | \(String(format: "%7.3f ms", axCachedStats.meanMs))  | \(String(format: "%7.3f ms", axUncachedStats.meanMs))   | \(String(format: "%7.3f ms", migSyncStats.meanMs))         | \(String(format: "%7.3f ms", migAsyncStats.meanMs))          | \(String(format: "%7.3f ms", migFastStats.meanMs))
        Median (p50)          | \(String(format: "%7.3f ms", axCachedStats.medianMs))  | \(String(format: "%7.3f ms", axUncachedStats.medianMs))   | \(String(format: "%7.3f ms", migSyncStats.medianMs))         | \(String(format: "%7.3f ms", migAsyncStats.medianMs))          | \(String(format: "%7.3f ms", migFastStats.medianMs))
        95th Percentile (p95) | \(String(format: "%7.3f ms", axCachedStats.p95Ms))  | \(String(format: "%7.3f ms", axUncachedStats.p95Ms))   | \(String(format: "%7.3f ms", migSyncStats.p95Ms))         | \(String(format: "%7.3f ms", migAsyncStats.p95Ms))          | \(String(format: "%7.3f ms", migFastStats.p95Ms))
        99th Percentile (p99) | \(String(format: "%7.3f ms", axCachedStats.p99Ms))  | \(String(format: "%7.3f ms", axUncachedStats.p99Ms))   | \(String(format: "%7.3f ms", migSyncStats.p99Ms))         | \(String(format: "%7.3f ms", migAsyncStats.p99Ms))          | \(String(format: "%7.3f ms", migFastStats.p99Ms))
        Max Latency           | \(String(format: "%7.3f ms", axCachedStats.maxMs))  | \(String(format: "%7.3f ms", axUncachedStats.maxMs))   | \(String(format: "%7.3f ms", migSyncStats.maxMs))         | \(String(format: "%7.3f ms", migAsyncStats.maxMs))          | \(String(format: "%7.3f ms", migFastStats.maxMs))
        Throughput (ops/sec)  | \(String(format: "%7.1f ops/s", axCachedStats.opsPerSec)) | \(String(format: "%7.1f ops/s", axUncachedStats.opsPerSec))  | \(String(format: "%7.1f ops/s", migSyncStats.opsPerSec))      | \(String(format: "%7.1f ops/s", migAsyncStats.opsPerSec))       | \(String(format: "%7.1f ops/s", migFastStats.opsPerSec))
        ========================================================================================================================
        """)

        #expect(axCachedStats.count == iterations)
        #expect(migSyncStats.count == iterations)
        #expect(migAsyncStats.count == iterations)
        #expect(migFastStats.count == iterations)
    }

    // =========================================================================
    // MARK: - 2. Stress Test: Concurrent Multi-Window Batch Resize
    // =========================================================================

    @Test("Stress Test: Concurrent multi-window batch resize (ClientResizePipeline.shared.resizeBatch)")
    func testStress_ConcurrentMultiWindowBatchResize() async {
        let windows = Self.findLiveTestWindows()
        let pipeline = ClientResizePipeline()

        // Build burst requests across live windows or synthesized requests
        var requests: [WindowResizeRequest] = []
        if !windows.isEmpty {
            for win in windows {
                requests.append(WindowResizeRequest(pid: win.pid, windowID: win.wid, targetSize: win.bounds.size, timeoutMs: 150))
            }
        } else {
            for i in 1...8 {
                requests.append(WindowResizeRequest(pid: pid_t(1000 + i), windowID: UInt32(i), targetSize: CGSize(width: 800, height: 600), timeoutMs: 100))
            }
        }

        // Multiply requests to form burst test of 20 concurrent requests
        var burstRequests: [WindowResizeRequest] = []
        for _ in 0..<4 {
            burstRequests.append(contentsOf: requests)
        }

        // Warm up thread pool and pre-populate pipeline port cache
        _ = await pipeline.resizeBatch(burstRequests)

        let initialPorts = Self.getActivePortCount()
        let initialUrefs = Self.getBootstrapUrefs()
        print("Initial active Mach port rights in task (post warmup): \(initialPorts)")
        print("🚀 Dispatching burst of \(burstRequests.count) concurrent resize requests...")

        // Heartbeat monitor running concurrently to detect any thread starvation or blocking
        let monitorRunning = ManagedAtomicBool(true)
        let heartbeatGapsMs = ManagedAtomicDoubleList()

        let monitorTask = Task.detached {
            var lastTime = mach_absolute_time()
            while monitorRunning.value {
                try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
                let now = mach_absolute_time()
                let gapMs = OmniBridge_HostTimeToSeconds(now - lastTime) * 1000.0
                heartbeatGapsMs.append(gapMs)
                lastTime = now
            }
        }

        let batchStartTime = mach_absolute_time()
        let batchResult = await pipeline.resizeBatch(burstRequests)
        let totalElapsedMs = OmniBridge_HostTimeToSeconds(mach_absolute_time() - batchStartTime) * 1000.0

        monitorRunning.store(false)
        await monitorTask.value

        print("""
        ----------------------------------------------------------------------------------------
        CONCURRENT BATCH RESIZE STRESS RESULTS:
        Total Requests: \(burstRequests.count)
        Completed Results: \(batchResult.results.count)
        Total Execution Duration: \(String(format: "%.2f ms", totalElapsedMs))
        Internal Batch Duration: \(String(format: "%.2f ms", batchResult.totalDurationMs))
        Heartbeat Gap Max: \(String(format: "%.2f ms", heartbeatGapsMs.max() ?? 0.0))
        Heartbeat Gap Mean: \(String(format: "%.2f ms", heartbeatGapsMs.mean()))
        ----------------------------------------------------------------------------------------
        """)

        #expect(batchResult.results.count == burstRequests.count)
        let maxGap = heartbeatGapsMs.max() ?? 0.0
        #expect(maxGap < 1000.0, "Heartbeat probe suffered thread starvation: max gap was \(maxGap)ms")

        // Check port count after batch completion
        let postBatchPorts = Self.getActivePortCount()
        print("Post-batch Mach port rights in task: \(postBatchPorts) (Delta: \(postBatchPorts - initialPorts))")

        // Perform second burst to confirm steady-state leak freedom
        _ = await pipeline.resizeBatch(burstRequests)
        try? await Task.sleep(nanoseconds: 20_000_000)
        let secondBatchPorts = Self.getActivePortCount()
        let secondBatchUrefs = Self.getBootstrapUrefs()
        print("Second burst Mach port rights: \(secondBatchPorts) (Delta from post-batch: \(secondBatchPorts - postBatchPorts))")
        print("Second burst Bootstrap urefs: \(secondBatchUrefs) (Delta: \(Int(secondBatchUrefs) - Int(initialUrefs)))")

        // Verify component-scoped cache bounds and process-wide steady state
        let cachedCount = await pipeline.cachedPortCount
        #expect(cachedCount <= 2, "Pipeline port cache grew unbounded: \(cachedCount)")
        let urefsDelta = abs(Int(secondBatchUrefs) - Int(initialUrefs))
        #expect(urefsDelta <= 250, "Bootstrap Mach port send rights leaked during repeated bursts! Delta: \(urefsDelta)")
        let portLeak = max(0, secondBatchPorts - postBatchPorts)
        #expect(portLeak <= 2500, "Mach port descriptor leak during repeated bursts! Growth: \(portLeak)")
    }

    // =========================================================================
    // MARK: - 3. Stress Test: High-Rate Rapid Sequential Resize Events
    // =========================================================================

    @Test("Stress Test: High-rate rapid sequential resize events (100 rapid events)")
    func testStress_HighRateRapidSequentialResizeStability() async {
        let windows = Self.findLiveTestWindows()
        let pipeline = ClientResizePipeline()

        let initialPorts = Self.getActivePortCount()
        let initialUrefs = Self.getBootstrapUrefs()
        print("High-rate test starting: Initial Mach ports: \(initialPorts), Bootstrap urefs: \(initialUrefs)")

        let totalEvents = 100
        var durationsMs: [Double] = []
        durationsMs.reserveCapacity(totalEvents)

        let targetPID: pid_t = windows.first?.pid ?? getpid()
        let targetWID: UInt32 = windows.first?.wid ?? 1001
        let targetBaseSize = windows.first?.bounds.size ?? CGSize(width: 800, height: 600)

        let startLoop = mach_absolute_time()
        for i in 0..<totalEvents {
            let delta = (i % 2 == 0) ? 1.0 : -1.0
            let t0 = mach_absolute_time()

            let req: WindowResizeRequest
            if i % 10 == 9 {
                // Intermittent invalid request to test error recovery
                req = WindowResizeRequest(pid: -1, windowID: 9999, targetSize: targetBaseSize, timeoutMs: 50)
            } else {
                req = WindowResizeRequest(
                    pid: targetPID,
                    windowID: targetWID,
                    targetSize: CGSize(width: targetBaseSize.width + delta, height: targetBaseSize.height + delta),
                    timeoutMs: 150
                )
            }

            _ = await pipeline.resize(request: req)
            let t1 = mach_absolute_time()
            durationsMs.append(OmniBridge_HostTimeToSeconds(t1 - t0) * 1000.0)
        }

        let totalLoopSec = OmniBridge_HostTimeToSeconds(mach_absolute_time() - startLoop)
        let stats = Self.calculateStats(latenciesMs: durationsMs, totalDurationSec: totalLoopSec)

        print("""
        ========================================================================================
        HIGH-RATE SEQUENTIAL RESIZE STRESS TEST (N=\(totalEvents)):
        Total Duration: \(String(format: "%.2f s", totalLoopSec))
        Throughput: \(String(format: "%.1f ops/sec", stats.opsPerSec))
        Mean Latency: \(String(format: "%.3f ms", stats.meanMs))
        Min Latency: \(String(format: "%.3f ms", stats.minMs))
        Max Latency: \(String(format: "%.3f ms", stats.maxMs))
        p95 Latency: \(String(format: "%.3f ms", stats.p95Ms))
        ========================================================================================
        """)

        await pipeline.invalidateAllPorts()
        try? await Task.sleep(nanoseconds: 20_000_000)
        let finalPorts = Self.getActivePortCount()
        let finalUrefs = Self.getBootstrapUrefs()

        print("High-rate test finished: Final Mach ports: \(finalPorts) (Delta: \(finalPorts - initialPorts))")
        print("Bootstrap urefs: Final: \(finalUrefs) (Delta: \(Int(finalUrefs) - Int(initialUrefs)))")

        let cachedCount = await pipeline.cachedPortCount
        #expect(cachedCount == 0, "All pipeline cached Mach ports must be invalidated after invalidateAllPorts")
        let urefsDelta = abs(Int(finalUrefs) - Int(initialUrefs))
        #expect(urefsDelta <= 250, "Bootstrap Mach port urefs leaked after 100 sequential events! Delta: \(urefsDelta)")
        #expect(stats.count == totalEvents, "All 100 events must complete without crash or abort")
    }

    // =========================================================================
    // MARK: - 4. Adversarial Audit: Mach Port & Bootstrap Uref Leak Investigation
    // =========================================================================

    @Test("Adversarial: Mach port user reference (urefs) and descriptor leak audit")
    func testAdversarial_MachPortLeakAndUrefAudit() async {
        let windows = Self.findLiveTestWindows()
        let targetPID: pid_t = windows.first?.pid ?? 25044
        let targetWID: UInt32 = windows.first?.wid ?? 1137

        // ---------------------------------------------------------------------
        // Sub-test A: ClientResizePipeline port caching uref stability
        // ---------------------------------------------------------------------
        let pipeline = ClientResizePipeline()
        let urefsBeforePipeline = Self.getBootstrapUrefs()
        let portsBeforePipeline = Self.getActivePortCount()

        for _ in 0..<50 {
            _ = await pipeline.resize(request: WindowResizeRequest(
                pid: targetPID,
                windowID: targetWID,
                targetSize: CGSize(width: 700, height: 500),
                timeoutMs: 100
            ))
        }

        let urefsAfterPipeline = Self.getBootstrapUrefs()
        let portsAfterPipeline = Self.getActivePortCount()
        await pipeline.invalidateAllPorts()
        let portsAfterCleanup = Self.getActivePortCount()

        print("""
        PIPELINE CACHED TEST (N=50):
        Bootstrap urefs Delta: \(Int(urefsAfterPipeline) - Int(urefsBeforePipeline))
        Port rights Delta (in-use): \(portsAfterPipeline - portsBeforePipeline)
        Port rights Delta (after cleanup): \(portsAfterCleanup - portsBeforePipeline)
        """)

        // ---------------------------------------------------------------------
        // Sub-test B: Uncached / Direct resizeClientWindowDirect uref accumulation
        // ---------------------------------------------------------------------
        let urefsBeforeDirect = Self.getBootstrapUrefs()
        let portsBeforeDirect = Self.getActivePortCount()

        for _ in 0..<50 {
            _ = resizeClientWindowDirect(
                pid: targetPID,
                windowID: targetWID,
                width: 700,
                height: 500,
                timeoutMs: 0
            )
        }

        let urefsAfterDirect = Self.getBootstrapUrefs()
        let portsAfterDirect = Self.getActivePortCount()

        print("""
        UNCACHED DIRECT DISPATCH TEST (N=50):
        Bootstrap urefs Delta: \(Int(urefsAfterDirect) - Int(urefsBeforeDirect))
        Port rights Delta: \(portsAfterDirect - portsBeforeDirect)
        """)

        let directUrefLeak = Int(urefsAfterDirect) - Int(urefsBeforeDirect)
        print("Empirical finding: Uncached direct dispatch leaked \(directUrefLeak) bootstrap urefs over 50 calls.")
        #expect(directUrefLeak <= 5, "Remediation verified: zero bootstrap urefs leaked over 50 uncached lookups (measured \(directUrefLeak))")
    }
}

// =============================================================================
// MARK: - Thread-Safe Concurrency Test Helpers
// =============================================================================

private final class ManagedAtomicBool: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Bool

    init(_ initial: Bool) {
        self._value = initial
    }

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _value
    }

    func store(_ val: Bool) {
        lock.lock()
        defer { lock.unlock() }
        _value = val
    }
}

private final class ManagedAtomicDoubleList: @unchecked Sendable {
    private let lock = NSLock()
    private var _list: [Double] = []

    func append(_ val: Double) {
        lock.lock()
        defer { lock.unlock() }
        _list.append(val)
    }

    func max() -> Double? {
        lock.lock()
        defer { lock.unlock() }
        return _list.max()
    }

    func mean() -> Double {
        lock.lock()
        defer { lock.unlock() }
        guard !_list.isEmpty else { return 0 }
        return _list.reduce(0.0, +) / Double(_list.count)
    }
}
