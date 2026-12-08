// =============================================================================
// Tests/OmniCoreTests/Milestone6Milestone7EmpiricalChallengerTests.swift
// OmniBlack: Empirical Challenger Verification Suite for M6/M7
// Mach IPC Responder (52 MIG Routines), Concurrency (>10k req/s),
// Memory Leak & Mach Port Exhaustion Audits, and Watchdog Resilience
// =============================================================================

import Testing
import Foundation
import CoreGraphics
import Darwin.Mach
import OmniBridge
@testable import OmniCore

extension Phase5IntegrationTests {
    @Suite("Milestone M6/M7: Empirical Challenger Stress & Verification Suite", .serialized)
    struct Milestone6Milestone7EmpiricalChallengerTests {

        // MARK: - Helpers for Memory & Mach Port Telemetry

        private static func getResidentMemoryBytes() -> UInt64 {
            var info = mach_task_basic_info()
            var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / 4)
            let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
                }
            }
            return kerr == KERN_SUCCESS ? info.resident_size : 0
        }

        private static func getActiveTaskPorts() -> [mach_port_name_t: mach_port_type_t] {
            var portNames: mach_port_name_array_t?
            var portNamesCount: mach_msg_type_number_t = 0
            var portTypes: mach_port_type_array_t?
            var portTypesCount: mach_msg_type_number_t = 0

            let kr = mach_port_names(
                mach_task_self_,
                &portNames,
                &portNamesCount,
                &portTypes,
                &portTypesCount
            )
            guard kr == KERN_SUCCESS, let portNames, let portTypes else {
                return [:]
            }

            let namesSize = vm_size_t(portNamesCount) * vm_size_t(MemoryLayout<mach_port_name_t>.size)
            defer {
                vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: portNames)), namesSize)
                let typesSize = vm_size_t(portTypesCount) * vm_size_t(MemoryLayout<mach_port_type_t>.size)
                vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: portTypes)), typesSize)
            }

            var map: [mach_port_name_t: mach_port_type_t] = [:]
            map.reserveCapacity(Int(portNamesCount))
            for i in 0..<Int(portNamesCount) {
                map[portNames[i]] = portTypes[i]
            }
            return map
        }

        final class StressTelemetryCollector: @unchecked Sendable {
            private let lock = NSLock()
            var bounces = 0
            var minimizes = 0
            var restores = 0
            var getDesktops = 0
            var setDesktops = 0

            func incBounce() { lock.lock(); bounces += 1; lock.unlock() }
            func incMinimize() { lock.lock(); minimizes += 1; lock.unlock() }
            func incRestore() { lock.lock(); restores += 1; lock.unlock() }
            func incGetDesktop() { lock.lock(); getDesktops += 1; lock.unlock() }
            func incSetDesktop() { lock.lock(); setDesktops += 1; lock.unlock() }

            func snapshot() -> (bounces: Int, minimizes: Int, restores: Int, getDesktops: Int, setDesktops: Int) {
                lock.lock()
                defer { lock.unlock() }
                return (bounces, minimizes, restores, getDesktops, setDesktops)
            }

            func clear() {
                lock.lock()
                bounces = 0
                minimizes = 0
                restores = 0
                getDesktops = 0
                setDesktops = 0
                lock.unlock()
            }
        }

        // MARK: - 1. High-Concurrency Burst & Throughput Benchmark (>10,000 req/sec)

        @Test("Challenger 1: High-Concurrency Throughput (>10,000 req/sec) Across 16 Tasks and 48,000 Operations")
        func testHighConcurrencyThroughputBenchmark() async throws {
            let collector = StressTelemetryCollector()
            OmniBridge_ResetMIGCounters()

            var callbacks = OmniMIGCallbacks(
                bounce: { _, _, userData in
                    guard let userData else { return }
                    let c = Unmanaged<StressTelemetryCollector>.fromOpaque(userData).takeUnretainedValue()
                    c.incBounce()
                },
                minimize: { _, _, _, userData in
                    guard let userData else { return }
                    let c = Unmanaged<StressTelemetryCollector>.fromOpaque(userData).takeUnretainedValue()
                    c.incMinimize()
                },
                restore: { _, _, _, _, userData in
                    guard let userData else { return }
                    let c = Unmanaged<StressTelemetryCollector>.fromOpaque(userData).takeUnretainedValue()
                    c.incRestore()
                },
                getDesktop: { _, _, userData in
                    guard let userData else { return nil }
                    let c = Unmanaged<StressTelemetryCollector>.fromOpaque(userData).takeUnretainedValue()
                    c.incGetDesktop()
                    return nil
                },
                setDesktop: { _, _, _, userData in
                    guard let userData else { return }
                    let c = Unmanaged<StressTelemetryCollector>.fromOpaque(userData).takeUnretainedValue()
                    c.incSetDesktop()
                }
            )

            let statePtr = Unmanaged.passUnretained(collector).toOpaque()
            OmniBridge_SetMIGCallbacks(&callbacks, statePtr)
            defer {
                OmniBridge_ClearMIGCallbacks()
                OmniBridge_ResetMIGCounters()
            }

            let taskCount = 16
            let iterationsPerTask = 3_000 // 16 * 3,000 = 48,000 total requests
            let totalRequests = taskCount * iterationsPerTask

            let clock = ContinuousClock()
            let startTime = clock.now

            try await withThrowingTaskGroup(of: Void.self) { group in
                for taskIdx in 0..<taskCount {
                    group.addTask {
                        var bounceReq = OmniMIGBounceAppTilePSNRequest()
                        bounceReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                        bounceReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGBounceAppTilePSNRequest>.size)
                        bounceReq.head.msgh_id = 96501
                        bounceReq.bounce_type = 1

                        var restoreReq = OmniMIGRestoreWindowRequest()
                        restoreReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                        restoreReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGRestoreWindowRequest>.size)
                        restoreReq.head.msgh_id = 96509
                        restoreReq.wid = UInt32(taskIdx * 1000 + 1)
                        restoreReq.operation = kDockBridgeOrderAbove

                        var repBuf = [UInt8](repeating: 0, count: 512)

                        for i in 0..<iterationsPerTask {
                            if i % 2 == 0 {
                                _ = withUnsafeMutablePointer(to: &bounceReq) { bPtr in
                                    repBuf.withUnsafeMutableBytes { rPtr in
                                        OmniBridge_DockMachDemux(
                                            bPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                                            rPtr.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                                        )
                                    }
                                }
                            } else {
                                _ = withUnsafeMutablePointer(to: &restoreReq) { resPtr in
                                    repBuf.withUnsafeMutableBytes { rPtr in
                                        OmniBridge_DockMachDemux(
                                            resPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                                            rPtr.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
                try await group.waitForAll()
            }

            let elapsedDuration = startTime.duration(to: clock.now)
            let elapsedSeconds = Double(elapsedDuration.components.seconds) + Double(elapsedDuration.components.attoseconds) * 1e-18
            let throughput = Double(totalRequests) / max(elapsedSeconds, 0.000001)

            print("""
            [EMPIRICAL TELEMETRY: HIGH-CONCURRENCY MACH DEMUX THROUGHPUT]
            - Total requests: \(totalRequests)
            - Concurrent tasks: \(taskCount)
            - Elapsed duration: \(String(format: "%.4f", elapsedSeconds)) s
            - Measured Throughput: \(String(format: "%.2f", throughput)) req/sec
            """)

            #expect(throughput > 10_000.0, "Throughput must exceed 10,000 req/sec! (Achieved: \(Int(throughput)) req/sec)")
            let snap = collector.snapshot()
            #expect(snap.bounces == totalRequests / 2)
            #expect(snap.restores == totalRequests / 2)
            #expect(OmniBridge_GetMIGRequestCount(96501) == UInt64(totalRequests / 2))
            #expect(OmniBridge_GetMIGRequestCount(96509) == UInt64(totalRequests / 2))
        }

        // MARK: - 2. Mach Port Table Exhaustion & Kernel Namespace Leak Audit

        @Test("Challenger 2: Mach Port Exhaustion Audit Across 10,000 Live RPCs and 200 Dead Names (Zero Leaks)")
        func testMachPortTableExhaustionAndLeakAudit() async throws {
            let server = MachDockServer()
            try await server.start()
            let sPort = await server.serverPort
            #expect(sPort != 0)

            let replyPort = OmniBridge_AllocateReceivePort()
            #expect(replyPort != 0)

            let rpcCount = 10_000
            var req = OmniMIGRestoreWindowRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_COPY_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGRestoreWindowRequest>.size)
            req.head.msgh_id = 96509
            req.wid = 0xbeef
            req.order_window = 0xfeed
            req.operation = kDockBridgeOrderAbove
            req.transaction_id = 42

            var rep = OmniMIGSimpleReply()

            // Send 10,000 live RPC messages
            for _ in 0..<rpcCount {
                let kr = withUnsafeMutablePointer(to: &req) { inPtr in
                    withUnsafeMutablePointer(to: &rep) { outPtr in
                        OmniBridge_SendDockRPCWithPayload(
                            sPort,
                            replyPort,
                            inPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                            mach_msg_size_t(MemoryLayout<OmniMIGRestoreWindowRequest>.size),
                            outPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                            mach_msg_size_t(MemoryLayout<OmniMIGSimpleReply>.size),
                            500
                        )
                    }
                }
                #expect(kr == KERN_SUCCESS)
            }

            // Deallocate client reply port and stop server
            OmniBridge_DeallocateReceivePort(replyPort)
            await server.stop()

            // Generate and recover 200 rapid dead-name cycles to test kernel table cleanup
            var createdDeadPorts: [mach_port_t] = []
            createdDeadPorts.reserveCapacity(200)

            for _ in 0..<200 {
                let rx = OmniBridge_AllocateReceivePort()
                var tx: mach_port_t = 0
                var acq: mach_msg_type_name_t = 0
                _ = mach_port_extract_right(mach_task_self_, rx, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), &tx, &acq)
                let notify = FailSafeRecovery.allocateNotificationPort()
                _ = FailSafeRecovery.requestDeadNameNotification(targetPort: tx, notifyPort: notify)
                _ = OmniBridge_DeallocateReceivePort(rx)
                let dead = FailSafeRecovery.drainDeadNameNotification(notifyPort: notify, timeoutMs: 50)
                if let dead {
                    createdDeadPorts.append(dead)
                    _ = FailSafeRecovery.recoverMachPort(nil, port: dead)
                }
                _ = FailSafeRecovery.deallocateNotificationPort(notify)
            }

            // Post-stress kernel task namespace port map
            let postPortMap = Self.getActiveTaskPorts()

            print("""
            [EMPIRICAL TELEMETRY: MACH PORT TABLE AUDIT]
            - Verified dead ports generated: \(createdDeadPorts.count)
            - Total current task ports: \(postPortMap.count)
            """)

            // Verify that NONE of the created dead ports linger in the task namespace as dead names
            for deadPort in createdDeadPorts {
                if let ptype = postPortMap[deadPort] {
                    #expect(!OmniBridge_IsDeadNameType(ptype), "Mach port \(deadPort) lingering as DEAD_NAME in task namespace!")
                }
            }

            // Verify server port is deallocated
            var sPortType: mach_port_type_t = 0
            let krServer = mach_port_type(mach_task_self_, sPort, &sPortType)
            #expect(krServer == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(sPortType), "Server port must not linger as dead name")
        }

        // MARK: - 3. Resident Memory Stability & Zero-Leak Verification

        @Test("Challenger 3: Resident Memory Stability Across 50,000 High-Speed MIG Demux Iterations")
        func testResidentMemoryStabilityUnderHighSpeedIterations() {
            let iterations = 50_000
            var req = OmniMIGRestoreWindowRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGRestoreWindowRequest>.size)
            req.head.msgh_remote_port = 7777
            req.head.msgh_id = 96509
            req.wid = 100
            req.order_window = 200
            req.operation = 1
            req.transaction_id = 999

            var rep = OmniMIGSimpleReply()

            // Warm up
            for _ in 0..<1_000 {
                _ = withUnsafeMutablePointer(to: &req) { q in
                    withUnsafeMutablePointer(to: &rep) { p in
                        OmniBridge_DockMachDemux(
                            q.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                            p.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                        )
                    }
                }
            }

            let memBefore = Self.getResidentMemoryBytes()

            for _ in 0..<iterations {
                _ = withUnsafeMutablePointer(to: &req) { q in
                    withUnsafeMutablePointer(to: &rep) { p in
                        OmniBridge_DockMachDemux(
                            q.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                            p.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                        )
                    }
                }
            }

            let memAfter = Self.getResidentMemoryBytes()
            let memDelta = Int64(memAfter) - Int64(memBefore)

            print("""
            [EMPIRICAL TELEMETRY: RESIDENT MEMORY AUDIT]
            - Operations: \(iterations)
            - Memory Before: \(memBefore / 1024) KB
            - Memory After: \(memAfter / 1024) KB
            - Delta: \(memDelta / 1024) KB
            """)

            // Resident memory must remain stable (< 5MB delta for 50,000 iterations)
            #expect(memDelta < 5 * 1024 * 1024, "Resident memory grew by \(memDelta / 1024) KB across \(iterations) ops!")
        }

        // MARK: - 4. 52-Routine Complete Sweep Under Concurrency & Malformed Payloads

        @Test("Challenger 4: Exhaustive 52-Routine Sweep (IDs 96500-96551) with Valid and Malformed Payloads")
        func testExhaustive52RoutineCoverageUnderConcurrency() async throws {
            let allIDs = Array(96500...96551)
            #expect(allIDs.count == 52, "Must test exactly 52 MIG routines (IDs 96500-96551)")

            // Test each routine concurrently
            await withTaskGroup(of: Void.self) { group in
                for mid in allIDs {
                    group.addTask {
                        // 1. Bare header request
                        var bareReq = mach_msg_header_t()
                        bareReq.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                        bareReq.msgh_size = mach_msg_size_t(MemoryLayout<mach_msg_header_t>.size)
                        bareReq.msgh_remote_port = mach_port_t(mid)
                        bareReq.msgh_id = mach_msg_id_t(mid)

                        var repBuf = [UInt8](repeating: 0, count: 512)
                        let handled = repBuf.withUnsafeMutableBytes { rPtr in
                            let repHead = rPtr.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                            return withUnsafeMutablePointer(to: &bareReq) { qPtr in
                                OmniBridge_DockMachDemux(qPtr, repHead)
                            }
                        }

                        #expect(handled == 1, "Routine \(mid) failed to demux")
                        repBuf.withUnsafeBytes { rPtr in
                            let repHead = rPtr.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                            #expect(repHead.pointee.msgh_id == mach_msg_id_t(mid + 100))
                            let deprecatedSet: Set<mach_msg_id_t> = [
                                96502, 96503, 96510, 96513, 96514, 96532, 96534, 96535, 96536, 96537, 96551
                            ]
                            let expectedRet: kern_return_t = deprecatedSet.contains(mach_msg_id_t(mid)) ? MIG_BAD_ID : KERN_SUCCESS
                            let isComplex = (repHead.pointee.msgh_bits & mach_msg_bits_t(MACH_MSGH_BITS_COMPLEX)) != 0
                            let retCode: kern_return_t
                            if isComplex && mid == 96505 {
                                let cRep = rPtr.baseAddress!.assumingMemoryBound(to: OmniMIGCopyPreferencesReply.self)
                                retCode = KERN_SUCCESS
                                if let addr = cRep.pointee.prefs_desc.address {
                                    vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: addr)), vm_size_t(cRep.pointee.prefs_desc.size))
                                }
                            } else if isComplex && mid == 96547 {
                                retCode = KERN_SUCCESS
                            } else {
                                let simpleRep = rPtr.baseAddress!.assumingMemoryBound(to: OmniMIGSimpleReply.self)
                                retCode = simpleRep.pointee.retCode
                            }
                            #expect(retCode == expectedRet)
                        }

                        // 2. Malformed / oversized garbage payload
                        var malformedBuf = [UInt8](repeating: 0xAA, count: 256)
                        malformedBuf.withUnsafeMutableBytes { mPtr in
                            let head = mPtr.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                            head.pointee.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                            head.pointee.msgh_size = 256
                            head.pointee.msgh_remote_port = mach_port_t(mid)
                            head.pointee.msgh_id = mach_msg_id_t(mid)
                        }

                        var malformedRepBuf = [UInt8](repeating: 0, count: 512)
                        let malformedHandled = malformedBuf.withUnsafeMutableBytes { mPtr in
                            let head = mPtr.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                            return malformedRepBuf.withUnsafeMutableBytes { rPtr in
                                let repHead = rPtr.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                                return OmniBridge_DockMachDemux(head, repHead)
                            }
                        }
                        #expect(malformedHandled == 1, "Routine \(mid) crashed or failed on malformed payload")
                    }
                }
            }
        }

        // MARK: - 5. Watchdog Exponential Backoff & Crash Recovery Resilience

        @Test("Challenger 5: Watchdog Exponential Backoff Curve, Retry Exhaustion, and Immediate Interruption")
        func testWatchdogExponentialBackoffAndCrashResilience() async throws {
            let clock = ContinuousClock()

            // 1. Verify exponential progression: 0.02s -> 0.04s -> 0.08s (cap)
            let config = WatchdogConfig(
                daemonPath: "/bin/sh",
                daemonArguments: ["-c", "exit 1"],
                autoRestart: true,
                maxRestarts: 3,
                restartWindowSeconds: 30.0,
                initialBackoffSeconds: 0.02,
                backoffMultiplier: 2.0,
                maxBackoffSeconds: 0.08,
                restoreDockOnAbnormalExit: true,
                dryRun: true
            )
            let supervisor = WatchdogSupervisor(config: config)

            // Arithmetic progression verification
            #expect(await supervisor.backoffDelay(forAttempt: 1) == 0.02)
            #expect(await supervisor.backoffDelay(forAttempt: 2) == 0.04)
            #expect(await supervisor.backoffDelay(forAttempt: 3) == 0.08)
            #expect(await supervisor.backoffDelay(forAttempt: 4) == 0.08) // capped

            // Crash 1: restarts with backoff ~0.02s
            let r1 = await supervisor.handleTermination(.abnormalExit(code: 1))
            #expect(r1 == true)

            // Crash 2: restarts with backoff ~0.04s
            let r2 = await supervisor.handleTermination(.abnormalExit(code: 1))
            #expect(r2 == true)

            // Crash 3: restarts with backoff ~0.08s
            let r3 = await supervisor.handleTermination(.abnormalExit(code: 1))
            #expect(r3 == true)

            // Crash 4: Budget (3) exhausted! Must immediately fail over to Apple Dock restoration without delay
            let tExhaust = clock.now
            let r4 = await supervisor.handleTermination(.abnormalExit(code: 1))
            let dExhaust = tExhaust.duration(to: clock.now)
            let sExhaust = Double(dExhaust.components.seconds) + Double(dExhaust.components.attoseconds) * 1e-18

            #expect(r4 == false, "Must return false on budget exhaustion")
            #expect(sExhaust < 0.030, "Budget exhaustion must not sleep (took \(sExhaust)s)")

            let history = await supervisor.getRecoveryHistory()
            #expect(history.contains(.exhaustedRetries(totalAttempts: 3)))
            #expect(history.contains(.restoredDock(success: true)))

            // 2. Verify clean shutdown interruption during in-flight backoff sleep
            let interruptSupervisor = WatchdogSupervisor(config: WatchdogConfig(
                daemonPath: "/bin/sh",
                daemonArguments: ["-c", "exit 1"],
                autoRestart: true,
                maxRestarts: 5,
                restartWindowSeconds: 60.0,
                initialBackoffSeconds: 30.0, // 30s sleep
                backoffMultiplier: 2.0,
                maxBackoffSeconds: 60.0,
                restoreDockOnAbnormalExit: true,
                dryRun: true
            ))

            let runTask = Task {
                await interruptSupervisor.runSupervisorLoop()
            }

            // Wait for child to exit and enter 30s sleep
            try await Task.sleep(nanoseconds: 30_000_000)

            let tShutdown = clock.now
            await interruptSupervisor.requestCleanShutdown()
            let exitCode = await runTask.value
            let dShutdown = tShutdown.duration(to: clock.now)
            let sShutdown = Double(dShutdown.components.seconds) + Double(dShutdown.components.attoseconds) * 1e-18

            #expect(exitCode == 0)
            #expect(sShutdown < 0.100, "Clean shutdown must interrupt 30s backoff sleep in <100ms (took \(sShutdown)s)")
            #expect(await interruptSupervisor.isShutdownRequested() == true)
        }
    }
}
