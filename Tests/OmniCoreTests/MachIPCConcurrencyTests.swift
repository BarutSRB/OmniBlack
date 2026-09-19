import Testing
import Foundation
import CoreGraphics
import OmniBridge
@testable import OmniCore

extension Phase5IntegrationTests {
    @Suite("OmniCore Mach IPC Concurrency, Throughput & Churn Challenge Tests")
    struct MachIPCConcurrencyTests {

        final class ThreadSafeEventCollector: @unchecked Sendable {
            private let lock = NSLock()
            var bounceCount: Int = 0
            var minimizeCount: Int = 0
            var restoreCount: Int = 0
            var setDesktopCount: Int = 0
            var getDesktopCount: Int = 0

            func incBounce() {
                lock.lock()
                bounceCount += 1
                lock.unlock()
            }

            func incMinimize() {
                lock.lock()
                minimizeCount += 1
                lock.unlock()
            }

            func incRestore() {
                lock.lock()
                restoreCount += 1
                lock.unlock()
            }

            func incSetDesktop() {
                lock.lock()
                setDesktopCount += 1
                lock.unlock()
            }

            func incGetDesktop() {
                lock.lock()
                getDesktopCount += 1
                lock.unlock()
            }

            func snapshot() -> (bounces: Int, minimizes: Int, restores: Int, setDesktops: Int, getDesktops: Int) {
                lock.lock()
                defer { lock.unlock() }
                return (bounceCount, minimizeCount, restoreCount, setDesktopCount, getDesktopCount)
            }

            func clear() {
                lock.lock()
                bounceCount = 0
                minimizeCount = 0
                restoreCount = 0
                setDesktopCount = 0
                getDesktopCount = 0
                lock.unlock()
            }
        }

        // =====================================================================
        // 1. Concurrent Multi-Thread Demux & Lockless Atomic Counters
        // =====================================================================

        @Test("Concurrent Multi-Thread Demux: Lockless Atomic Counters & Callback Consistency")
        func testConcurrentDemuxAtomicCountersAndCallbacks() async throws {
            let collector = ThreadSafeEventCollector()
            collector.clear()
            OmniBridge_ResetMIGCounters()

            var callbacks = OmniMIGCallbacks(
                bounce: { _, _, userData in
                    guard let userData else { return }
                    let col = Unmanaged<ThreadSafeEventCollector>.fromOpaque(userData).takeUnretainedValue()
                    col.incBounce()
                },
                minimize: { _, _, _, userData in
                    guard let userData else { return }
                    let col = Unmanaged<ThreadSafeEventCollector>.fromOpaque(userData).takeUnretainedValue()
                    col.incMinimize()
                },
                restore: { _, _, _, _, userData in
                    guard let userData else { return }
                    let col = Unmanaged<ThreadSafeEventCollector>.fromOpaque(userData).takeUnretainedValue()
                    col.incRestore()
                },
                getDesktop: { _, _, userData in
                    guard let userData else { return nil }
                    let col = Unmanaged<ThreadSafeEventCollector>.fromOpaque(userData).takeUnretainedValue()
                    col.incGetDesktop()
                    return nil
                },
                setDesktop: { _, _, _, userData in
                    guard let userData else { return }
                    let col = Unmanaged<ThreadSafeEventCollector>.fromOpaque(userData).takeUnretainedValue()
                    col.incSetDesktop()
                }
            )

            let statePtr = Unmanaged.passUnretained(collector).toOpaque()
            OmniBridge_SetMIGCallbacks(&callbacks, statePtr)
            defer {
                OmniBridge_ClearMIGCallbacks()
                OmniBridge_ResetMIGCounters()
            }

            let threadCount = 8
            let opsPerThread = 1_000 // Each thread dispatches 4 * 1000 = 4,000 requests. Total = 32,000 requests.

            try await withThrowingTaskGroup(of: Void.self) { group in
                for threadIdx in 0..<threadCount {
                    group.addTask {
                        // Reusable buffers per task to avoid heap reallocation overhead
                        var bounceReq = OmniMIGBounceAppTilePSNRequest()
                        bounceReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                        bounceReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGBounceAppTilePSNRequest>.size)
                        bounceReq.head.msgh_id = 96501
                        bounceReq.bounce_type = 1

                        var restoreReq = OmniMIGRestoreWindowRequest()
                        restoreReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                        restoreReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGRestoreWindowRequest>.size)
                        restoreReq.head.msgh_id = 96509
                        restoreReq.wid = UInt32(threadIdx * 10000 + 1)
                        restoreReq.operation = kDockBridgeOrderAbove

                        var rectReq = mach_msg_header_t()
                        rectReq.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                        rectReq.msgh_size = mach_msg_size_t(MemoryLayout<mach_msg_header_t>.size)
                        rectReq.msgh_id = 96519

                        var getDeskReq = OmniMIGGetDesktopRequest()
                        getDeskReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                        getDeskReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetDesktopRequest>.size)
                        getDeskReq.head.msgh_id = 96547
                        getDeskReq.display_id = UInt32(threadIdx)

                        var repBuf = [UInt8](repeating: 0, count: 512)

                        for _ in 0..<opsPerThread {
                            // 96501 Bounce
                            _ = withUnsafeMutablePointer(to: &bounceReq) { bPtr in
                                repBuf.withUnsafeMutableBytes { rPtr in
                                    OmniBridge_DockMachDemux(
                                        bPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                                        rPtr.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                                    )
                                }
                            }

                            // 96509 Restore
                            _ = withUnsafeMutablePointer(to: &restoreReq) { resPtr in
                                repBuf.withUnsafeMutableBytes { rPtr in
                                    OmniBridge_DockMachDemux(
                                        resPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                                        rPtr.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                                    )
                                }
                            }

                            // 96519 Rect
                            _ = withUnsafeMutablePointer(to: &rectReq) { rcPtr in
                                repBuf.withUnsafeMutableBytes { rPtr in
                                    OmniBridge_DockMachDemux(
                                        rcPtr,
                                        rPtr.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                                    )
                                }
                            }

                            // 96547 GetDesktop
                            _ = withUnsafeMutablePointer(to: &getDeskReq) { gdPtr in
                                repBuf.withUnsafeMutableBytes { rPtr in
                                    OmniBridge_DockMachDemux(
                                        gdPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                                        rPtr.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                                    )
                                }
                            }
                        }
                    }
                }
                try await group.waitForAll()
            }

            let expectedPerRoutine = UInt64(threadCount * opsPerThread) // 8,000 each
            #expect(OmniBridge_GetMIGRequestCount(96501) == expectedPerRoutine, "Atomic counter 96501 mismatch")
            #expect(OmniBridge_GetMIGRequestCount(96509) == expectedPerRoutine, "Atomic counter 96509 mismatch")
            #expect(OmniBridge_GetMIGRequestCount(96519) == expectedPerRoutine, "Atomic counter 96519 mismatch")
            #expect(OmniBridge_GetMIGRequestCount(96547) == expectedPerRoutine, "Atomic counter 96547 mismatch")

            let snap = collector.snapshot()
            #expect(snap.bounces == Int(expectedPerRoutine), "Callback count for bounce mismatch")
            #expect(snap.restores == Int(expectedPerRoutine), "Callback count for restore mismatch")
            #expect(snap.getDesktops == Int(expectedPerRoutine), "Callback count for getDesktop mismatch")
        }

        // =====================================================================
        // 2. High-Throughput Burst Performance (>10,000 req/sec) with Live Callbacks
        // =====================================================================

        @Test("High-Throughput Burst: >10,000 req/sec Through Demuxer With Live Callbacks")
        func testHighThroughputBurstWithLiveCallbacks() async throws {
            let collector = ThreadSafeEventCollector()
            collector.clear()
            OmniBridge_ResetMIGCounters()

            var callbacks = OmniMIGCallbacks(
                bounce: { _, _, userData in
                    guard let userData else { return }
                    let col = Unmanaged<ThreadSafeEventCollector>.fromOpaque(userData).takeUnretainedValue()
                    col.incBounce()
                },
                minimize: { _, _, _, _ in },
                restore: { _, _, _, _, _ in },
                getDesktop: { _, _, _ in nil },
                setDesktop: { _, _, _, _ in }
            )

            let statePtr = Unmanaged.passUnretained(collector).toOpaque()
            OmniBridge_SetMIGCallbacks(&callbacks, statePtr)
            defer {
                OmniBridge_ClearMIGCallbacks()
                OmniBridge_ResetMIGCounters()
            }

            let totalRequests = 20_000

            var bounceReq = OmniMIGBounceAppTilePSNRequest()
            bounceReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            bounceReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGBounceAppTilePSNRequest>.size)
            bounceReq.head.msgh_id = 96501
            bounceReq.bounce_type = 2

            var rep = OmniMIGSimpleReply()

            let startTime = CFAbsoluteTimeGetCurrent()

            withUnsafeMutablePointer(to: &bounceReq) { bPtr in
                withUnsafeMutablePointer(to: &rep) { rPtr in
                    let reqHdr = bPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    let repHdr = rPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    for _ in 0..<totalRequests {
                        _ = OmniBridge_DockMachDemux(reqHdr, repHdr)
                    }
                }
            }

            let elapsed = CFAbsoluteTimeGetCurrent() - startTime
            let throughput = Double(totalRequests) / max(elapsed, 0.000001)

            #expect(OmniBridge_GetMIGRequestCount(96501) == UInt64(totalRequests))
            #expect(collector.snapshot().bounces == totalRequests)
            #expect(throughput > 10_000.0, "Throughput must exceed 10,000 req/sec (Achieved: \(Int(throughput)) req/sec in \(String(format: "%.4f", elapsed))s)")
        }

        // =====================================================================
        // 3. Callback Registration Churn Under Concurrent Message Arrival
        // =====================================================================

        @Test("Callback Churn Resilience: Concurrent Set/Clear Under Message Storm Never Crashes or Deadlocks")
        func testCallbackChurnUnderConcurrentTraffic() async throws {
            let collector = ThreadSafeEventCollector()
            collector.clear()
            OmniBridge_ResetMIGCounters()

            let isRunning = ManagedAtomicFlag(initialValue: true)

            let senderThreads = 6
            let messagesPerSender = 5_000 // 30,000 messages total

            try await withThrowingTaskGroup(of: Void.self) { group in
                // Mutator Task: Toggles callbacks between cb1, cb2, and clear
                group.addTask {
                    var cb1 = OmniMIGCallbacks(
                        bounce: { _, _, userData in
                            guard let userData else { return }
                            let col = Unmanaged<ThreadSafeEventCollector>.fromOpaque(userData).takeUnretainedValue()
                            col.incBounce()
                        },
                        minimize: nil,
                        restore: nil,
                        getDesktop: nil,
                        setDesktop: nil
                    )

                    var cb2 = OmniMIGCallbacks(
                        bounce: { _, _, userData in
                            guard let userData else { return }
                            let col = Unmanaged<ThreadSafeEventCollector>.fromOpaque(userData).takeUnretainedValue()
                            col.incBounce()
                        },
                        minimize: nil,
                        restore: { _, _, _, _, userData in
                            guard let userData else { return }
                            let col = Unmanaged<ThreadSafeEventCollector>.fromOpaque(userData).takeUnretainedValue()
                            col.incRestore()
                        },
                        getDesktop: nil,
                        setDesktop: nil
                    )

                    let taskStatePtr = Unmanaged.passUnretained(collector).toOpaque()
                    var toggle = 0
                    while isRunning.load() {
                        toggle = (toggle + 1) % 3
                        switch toggle {
                        case 0:
                            OmniBridge_SetMIGCallbacks(&cb1, taskStatePtr)
                        case 1:
                            OmniBridge_SetMIGCallbacks(&cb2, taskStatePtr)
                        default:
                            OmniBridge_ClearMIGCallbacks()
                        }
                        // Micro yield
                        try? await Task.sleep(nanoseconds: 100_000)
                    }
                }

                // 6 Sender Tasks blasting messages into demuxer
                for _ in 0..<senderThreads {
                    group.addTask {
                        var bounceReq = OmniMIGBounceAppTilePSNRequest()
                        bounceReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                        bounceReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGBounceAppTilePSNRequest>.size)
                        bounceReq.head.msgh_id = 96501
                        bounceReq.bounce_type = 1

                        var rep = OmniMIGSimpleReply()

                        for _ in 0..<messagesPerSender {
                            _ = withUnsafeMutablePointer(to: &bounceReq) { bPtr in
                                withUnsafeMutablePointer(to: &rep) { rPtr in
                                    OmniBridge_DockMachDemux(
                                        bPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                                        rPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                                    )
                                }
                            }
                        }
                    }
                }

                // Wait for sender tasks to complete
                // Note: First 1 task in group is mutator, next 6 are senders
                var sendersFinished = 0
                for try await _ in group {
                    sendersFinished += 1
                    if sendersFinished == senderThreads {
                        // Senders finished, stop mutator
                        isRunning.store(false)
                        break
                    }
                }
            }

            OmniBridge_ClearMIGCallbacks()

            let totalDispatched = senderThreads * messagesPerSender
            #expect(OmniBridge_GetMIGRequestCount(96501) == UInt64(totalDispatched), "Atomic counter must reflect exactly all messages even during callback churn")

            // Callbacks received will be <= totalDispatched because ClearMIGCallbacks is called concurrently, but must not crash
            let snap = collector.snapshot()
            #expect(snap.bounces <= totalDispatched)
            #expect(snap.bounces > 0, "Some callbacks should have been processed while active")
        }

        // =====================================================================
        // 4. Live Mach Port High-Throughput Burst (>10,000 req/sec) With Callbacks
        // =====================================================================

        @Test("Live Mach RPC Burst: >10,000 req/sec Across Mach Ports to MachDockServer with Event Ingestion")
        func testLiveMachPortHighThroughputWithCallbacks() async throws {
            let server = MachDockServer()
            try await server.start()
            let serverPort = await server.serverPort
            #expect(serverPort != 0)
            defer {
                Task { await server.stop() }
            }

            let receivedCount = ManagedAtomicCounter()
            await server.setEventHandler { _ in
                receivedCount.increment()
            }

            let clientReplyPort = OmniBridge_AllocateReceivePort()
            defer { _ = OmniBridge_DeallocateReceivePort(clientReplyPort) }

            let totalRequests = 10_000

            var restoreReq = OmniMIGRestoreWindowRequest()
            restoreReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_COPY_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            restoreReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGRestoreWindowRequest>.size)
            restoreReq.head.msgh_id = 96509
            restoreReq.wid = 4096
            restoreReq.order_window = 1024
            restoreReq.operation = kDockBridgeOrderAbove
            restoreReq.transaction_id = 999

            var reply = OmniMIGSimpleReply()

            let startTime = CFAbsoluteTimeGetCurrent()

            for _ in 0..<totalRequests {
                let kr = withUnsafeMutablePointer(to: &restoreReq) { inPtr in
                    withUnsafeMutablePointer(to: &reply) { outPtr in
                        OmniBridge_SendDockRPCWithPayload(
                            serverPort,
                            clientReplyPort,
                            inPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                            mach_msg_size_t(MemoryLayout<OmniMIGRestoreWindowRequest>.size),
                            outPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                            mach_msg_size_t(MemoryLayout<OmniMIGSimpleReply>.size),
                            1000
                        )
                    }
                }
                #expect(kr == KERN_SUCCESS)
            }

            let elapsed = CFAbsoluteTimeGetCurrent() - startTime
            let throughput = Double(totalRequests) / max(elapsed, 0.000001)

            #expect(throughput > 10_000.0, "Mach RPC throughput with live callbacks must exceed 10,000 req/sec (Achieved: \(Int(throughput)) req/sec in \(String(format: "%.4f", elapsed))s)")
            #expect(receivedCount.get() == totalRequests, "All 10,000 live events must be received by the MachDockServer event handler")

            await server.stop()
        }

        // =====================================================================
        // 5. Desktop Resolver: Vulnerability Analysis & Lifetime Validation
        // =====================================================================

        @Test("Desktop Resolver: Serial Invocations Allocate Independent Pointers")
        func testDesktopResolverSerialLifetime() {
            let bridgeState = MachDockServerBridgeState()
            bridgeState.setDesktopResolver { displayId, spaceUUID in
                return "/System/Library/Wallpapers/Display_\(displayId)_\(spaceUUID).heic"
            }

            let ptr1 = bridgeState.resolveDesktop(displayID: 1, spaceUUID: "SPACE_ONE")
            #expect(ptr1 != nil)
            if let ptr1 {
                let str1 = String(cString: ptr1)
                #expect(str1 == "/System/Library/Wallpapers/Display_1_SPACE_ONE.heic")
                free(UnsafeMutableRawPointer(mutating: ptr1))
            }

            let ptr2 = bridgeState.resolveDesktop(displayID: 2, spaceUUID: "SPACE_TWO")
            #expect(ptr2 != nil)
            if let ptr2 {
                let str2 = String(cString: ptr2)
                #expect(str2 == "/System/Library/Wallpapers/Display_2_SPACE_TWO.heic")
                free(UnsafeMutableRawPointer(mutating: ptr2))
            }
        }

        @Test("Desktop Resolver: Concurrent Multi-Threaded Invocations Guard Against Use-After-Free and Heap Corruption")
        func testConcurrentDesktopResolverUnderHeavyMultiThreadedLoad() async throws {
            let bridgeState = MachDockServerBridgeState()
            bridgeState.setDesktopResolver { displayId, spaceUUID in
                return "/System/Library/Wallpapers/Display_\(displayId)_\(spaceUUID).heic"
            }

            let threadCount = 8
            let iterationsPerThread = 2_000
            let totalOperations = threadCount * iterationsPerThread
            let successCount = ManagedAtomicCounter()
            let failureCount = ManagedAtomicCounter()

            await withTaskGroup(of: Void.self) { group in
                for threadId in 0..<threadCount {
                    group.addTask {
                        for i in 0..<iterationsPerThread {
                            let spaceUUID = "SPACE_\(threadId)_\(i)"
                            let expected = "/System/Library/Wallpapers/Display_\(threadId)_\(spaceUUID).heic"

                            if let ptr = bridgeState.resolveDesktop(displayID: UInt32(threadId), spaceUUID: spaceUUID) {
                                let actual = String(cString: ptr)
                                free(UnsafeMutableRawPointer(mutating: ptr))
                                if actual == expected {
                                    successCount.increment()
                                } else {
                                    failureCount.increment()
                                }
                            } else {
                                failureCount.increment()
                            }
                        }
                    }
                }
            }

            #expect(failureCount.get() == 0, "Desktop resolver produced corrupted strings under concurrency!")
            #expect(successCount.get() == totalOperations, "Expected \(totalOperations) successful resolutions, got \(successCount.get())")
        }

        @Test("Desktop Resolver: Concurrent Dynamic Reconfiguration and Multi-Threaded Queries Guard Against Races and Leaks")
        func testConcurrentDesktopResolverDynamicReconfiguration() async {
            let bridgeState = MachDockServerBridgeState()
            let isRunning = ManagedAtomicFlag(initialValue: true)
            let queryThreadCount = 8
            let queriesPerThread = 2_000
            let totalQueries = queryThreadCount * queriesPerThread
            let successfulQueryCount = ManagedAtomicCounter()
            let nilQueryCount = ManagedAtomicCounter()
            let corruptionCount = ManagedAtomicCounter()

            await withTaskGroup(of: Void.self) { group in
                // Reconfiguration mutator task: rapidly mutates resolver between 4 different states
                group.addTask {
                    var counter = 0
                    while isRunning.load() {
                        counter += 1
                        switch counter % 4 {
                        case 0:
                            bridgeState.setDesktopResolver(nil)
                        case 1:
                            bridgeState.setDesktopResolver { did, uuid in
                                return "/System/Library/Wallpapers/Alpha_\(did)_\(uuid).heic"
                            }
                        case 2:
                            bridgeState.setDesktopResolver { did, uuid in
                                return "/System/Library/Wallpapers/Beta_\(did)_\(uuid).heic"
                            }
                        default:
                            bridgeState.setDesktopResolver { _, _ in
                                return ""
                            }
                        }
                        try? await Task.sleep(nanoseconds: 50_000)
                    }
                }

                // 8 Query Tasks: simultaneously querying resolver under churn
                for threadId in 0..<queryThreadCount {
                    group.addTask {
                        for i in 0..<queriesPerThread {
                            let spaceUUID = "UUID_\(threadId)_\(i)"
                            let expectedAlpha = "/System/Library/Wallpapers/Alpha_\(threadId)_\(spaceUUID).heic"
                            let expectedBeta = "/System/Library/Wallpapers/Beta_\(threadId)_\(spaceUUID).heic"

                            if let ptr = bridgeState.resolveDesktop(displayID: UInt32(threadId), spaceUUID: spaceUUID) {
                                let actual = String(cString: ptr)
                                free(UnsafeMutableRawPointer(mutating: ptr))
                                if actual == expectedAlpha || actual == expectedBeta || actual == "" {
                                    successfulQueryCount.increment()
                                } else {
                                    corruptionCount.increment()
                                }
                            } else {
                                // nil is valid when resolver was set to nil
                                nilQueryCount.increment()
                            }
                        }
                    }
                }

                // Wait until all queries are processed
                while (successfulQueryCount.get() + nilQueryCount.get()) < totalQueries {
                    try? await Task.sleep(nanoseconds: 1_000_000)
                }

                isRunning.store(false)
                group.cancelAll()
            }

            #expect(corruptionCount.get() == 0, "Corrupted string encountered during resolver reconfiguration churn!")
            #expect((successfulQueryCount.get() + nilQueryCount.get()) == totalQueries, "Total operations must equal totalQueries")
            #expect(successfulQueryCount.get() > 0, "Expected some successful resolutions")
        }
    }


    /// Thread-safe counter for event tracking
    final class ManagedAtomicCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var val: Int = 0

        func increment() {
            lock.lock()
            val += 1
            lock.unlock()
        }

        func get() -> Int {
            lock.lock()
            defer { lock.unlock() }
            return val
        }
    }

    /// Simple atomic flag for cooperative termination across concurrent tasks
    final class ManagedAtomicFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var flag: Bool

        init(initialValue: Bool) {
            self.flag = initialValue
        }

        func store(_ value: Bool) {
            lock.lock()
            flag = value
            lock.unlock()
        }

        func load() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return flag
        }
    }
}
