import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore Phase 5: Stress, Watchdog & End-to-End Integration Tests", .serialized)
struct Phase5IntegrationTests {

    // =========================================================================
    // MARK: - 1. Mach IPC Dummy Responder Stress & Rapid Burst Tests
    // =========================================================================

    @Test("MachDockServer: Lifecycle Start and Stop")
    func testMachServerLifecycle() async throws {
        let server = MachDockServer()
        #expect(await server.isRunning == false)
        #expect(await server.serverPort == 0)

        try await server.start()
        #expect(await server.isRunning == true)
        let port = await server.serverPort
        #expect(port != 0)

        await server.stop()
        #expect(await server.isRunning == false)
        #expect(await server.serverPort == 0)
    }

    @Test("MachDockServer: Burst GetRectAndOrientation (96519) Returns Standard Geometry")
    func testMachBurstGetRectAndOrientation() async throws {
        let server = MachDockServer()
        try await server.start()
        let serverPort = await server.serverPort
        #expect(serverPort != 0)

        let replyPort = OmniBridge_AllocateReceivePort()
        #expect(replyPort != 0)
        defer {
            _ = OmniBridge_DeallocateReceivePort(replyPort)
        }

        var reply = OmniMIGGetRectReply()

        // Rapid burst of 1,000 requests for 96519
        for _ in 0..<1_000 {
            let kr = withUnsafeMutablePointer(to: &reply) { repPtr in
                repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { headerPtr in
                    OmniBridge_SendDockRPC(
                        serverPort,
                        replyPort,
                        96519,
                        headerPtr,
                        mach_msg_size_t(MemoryLayout<OmniMIGGetRectReply>.size),
                        1000
                    )
                }
            }

            #expect(kr == KERN_SUCCESS)
            #expect(reply.head.msgh_id == 96619)
            #expect(reply.retCode == KERN_SUCCESS)
            #expect(reply.orientation == 1) // bottom
            #expect(reply.pinning == 2)     // middle
            #expect(reply.rect == CGRect.zero)
        }

        await server.stop()
    }

    @Test("MachDockServer: Burst Generic Routines Return Success")
    func testMachBurstGenericRoutines() async throws {
        let server = MachDockServer()
        try await server.start()
        let serverPort = await server.serverPort

        let replyPort = OmniBridge_AllocateReceivePort()
        #expect(replyPort != 0)
        defer {
            _ = OmniBridge_DeallocateReceivePort(replyPort)
        }

        let routineIDs: [mach_msg_id_t] = [
            96500, // SetItemTitle
            96501, // BounceAppTile
            96504, // SetDragStatus
            96507, // MinimizeWindowWithTitle
            96508, // MinimizeManyWindowsWithTitle
            96509, // RestoreWindowWithOrder
            96511, // RemoveWindow
            96512, // UpdateWindow
            96515, // RestoreItemAsync
            96547, // GetDesktopForDisplayAndSpace
            96548, // SetDesktopForDisplayAndSpace
            96551  // SetProcessRecents
        ]

        var reply = OmniMIGSimpleReply()

        for routineID in routineIDs {
            for _ in 0..<50 {
                let kr = withUnsafeMutablePointer(to: &reply) { repPtr in
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { headerPtr in
                        OmniBridge_SendDockRPC(
                            serverPort,
                            replyPort,
                            routineID,
                            headerPtr,
                            mach_msg_size_t(MemoryLayout<OmniMIGSimpleReply>.size),
                            1000
                        )
                    }
                }
                #expect(kr == KERN_SUCCESS)
                #expect(reply.head.msgh_id == routineID + 100)
                #expect(reply.retCode == KERN_SUCCESS)
            }
        }

        await server.stop()
    }

    @Test("MachDockServer: Invalid Msg IDs Return MIG_BAD_ID")
    func testMachInvalidMsgIDs() async throws {
        let server = MachDockServer()
        try await server.start()
        let serverPort = await server.serverPort

        let replyPort = OmniBridge_AllocateReceivePort()
        defer { _ = OmniBridge_DeallocateReceivePort(replyPort) }

        let invalidIDs: [mach_msg_id_t] = [1000, 96499, 96552, 99999, -1]
        var reply = OmniMIGSimpleReply()

        for badID in invalidIDs {
            let kr = withUnsafeMutablePointer(to: &reply) { repPtr in
                repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { headerPtr in
                    OmniBridge_SendDockRPC(
                        serverPort,
                        replyPort,
                        badID,
                        headerPtr,
                        mach_msg_size_t(MemoryLayout<OmniMIGSimpleReply>.size),
                        1000
                    )
                }
            }
            #expect(kr == KERN_SUCCESS)
            #expect(reply.retCode == MIG_BAD_ID)
        }

        await server.stop()
    }

    @Test("MachDockServer: High-Throughput 10,000 Request Rapid Stress Burst")
    func testMachHighThroughput10kBurst() async throws {
        let server = MachDockServer()
        try await server.start()
        let serverPort = await server.serverPort

        let replyPort = OmniBridge_AllocateReceivePort()
        defer { _ = OmniBridge_DeallocateReceivePort(replyPort) }

        var reply = OmniMIGSimpleReply()
        let totalRequests = 10_000

        let startTime = CFAbsoluteTimeGetCurrent()

        for i in 0..<totalRequests {
            let msgID = mach_msg_id_t(96500 + (i % 52))
            let kr = withUnsafeMutablePointer(to: &reply) { repPtr in
                repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { headerPtr in
                    OmniBridge_SendDockRPC(
                        serverPort,
                        replyPort,
                        msgID,
                        headerPtr,
                        mach_msg_size_t(MemoryLayout<OmniMIGSimpleReply>.size),
                        1000
                    )
                }
            }
            #expect(kr == KERN_SUCCESS)
        }

        let elapsed = CFAbsoluteTimeGetCurrent() - startTime
        let reqPerSec = Double(totalRequests) / max(elapsed, 0.0001)

        #expect(elapsed > 0)
        #expect(reqPerSec >= 10_000, "Dummy responder must process >= 10,000 req/sec (Achieved: \(Int(reqPerSec)) req/s in \(String(format: "%.3f", elapsed))s)")

        await server.stop()
    }

    @Test("MachDockServer: Concurrent Multi-Task Rapid Burst")
    func testMachConcurrentBurst() async throws {
        let server = MachDockServer()
        try await server.start()
        let serverPort = await server.serverPort

        let taskCount = 4
        let requestsPerTask = 2_500 // Total = 10,000 requests

        let start = CFAbsoluteTimeGetCurrent()

        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<taskCount {
                group.addTask {
                    let taskReplyPort = OmniBridge_AllocateReceivePort()
                    defer { _ = OmniBridge_DeallocateReceivePort(taskReplyPort) }

                    var reply = OmniMIGSimpleReply()
                    var successes = 0

                    for i in 0..<requestsPerTask {
                        let routineID = mach_msg_id_t(96500 + (i % 52))
                        let kr = withUnsafeMutablePointer(to: &reply) { repPtr in
                            repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { headerPtr in
                                OmniBridge_SendDockRPC(
                                    serverPort,
                                    taskReplyPort,
                                    routineID,
                                    headerPtr,
                                    mach_msg_size_t(MemoryLayout<OmniMIGSimpleReply>.size),
                                    1000
                                )
                            }
                        }
                        if kr == KERN_SUCCESS {
                            successes += 1
                        }
                    }
                    return successes
                }
            }

            var totalSuccess = 0
            for try await successes in group {
                totalSuccess += successes
            }

            #expect(totalSuccess == taskCount * requestsPerTask)
        }

        let elapsed = CFAbsoluteTimeGetCurrent() - start
        let total = taskCount * requestsPerTask
        let rate = Double(total) / max(elapsed, 0.0001)
        #expect(rate >= 10_000, "Concurrent responder throughput must be >= 10,000 req/sec (Achieved: \(Int(rate)) req/s)")

        await server.stop()
    }

    @Test("MachDockServer: Streams Live MIG Events to AsyncStream Consumer")
    func testMachDockServerAsyncStreamIntegration() async throws {
        let server = MachDockServer()
        try await server.start()
        let serverPort = await server.serverPort
        #expect(serverPort != 0)

        let eventsStream = await server.events()

        // Send RestoreWindowWithOrder RPC (96509)
        var restoreReq = OmniMIGRestoreWindowRequest()
        restoreReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_COPY_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        restoreReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGRestoreWindowRequest>.size)
        restoreReq.head.msgh_id = 96509
        restoreReq.wid = 5001
        restoreReq.order_window = 5002
        restoreReq.operation = kDockBridgeOrderAbove
        restoreReq.transaction_id = 12345

        var reply = OmniMIGSimpleReply()
        let kr = withUnsafeMutablePointer(to: &restoreReq) { inPtr in
            withUnsafeMutablePointer(to: &reply) { outPtr in
                OmniBridge_SendDockRPCWithPayload(
                    serverPort,
                    0,
                    inPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    mach_msg_size_t(MemoryLayout<OmniMIGRestoreWindowRequest>.size),
                    outPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    mach_msg_size_t(MemoryLayout<OmniMIGSimpleReply>.size),
                    1000
                )
            }
        }

        #expect(kr == KERN_SUCCESS)
        #expect(reply.head.msgh_id == 96609)
        #expect(reply.retCode == KERN_SUCCESS)

        // Read event from stream with timeout
        var receivedEvent: DockMIGEvent?
        for await event in eventsStream {
            receivedEvent = event
            break
        }

        #expect(receivedEvent == .restore(wid: 5001, orderWid: 5002, operation: kDockBridgeOrderAbove, txId: 12345))

        await server.stop()
    }

    @Test("MachDockServer: Synchronous Desktop Path Resolution via RPC")
    func testMachDockServerDesktopResolver() async throws {
        let server = MachDockServer()
        let customPath = "/Library/Wallpapers/Obsidian_Deep_Space.heic"

        await server.setDesktopPathResolver { displayId, spaceUUID in
            if displayId == 1 && spaceUUID == "DESKTOP-TEST-UUID" {
                return customPath
            }
            return nil
        }

        try await server.start()
        let serverPort = await server.serverPort
        #expect(serverPort != 0)

        var getReq = OmniMIGGetDesktopRequest()
        getReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_COPY_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        getReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetDesktopRequest>.size)
        getReq.head.msgh_id = 96547
        getReq.display_id = 1
        let uuidStr = "DESKTOP-TEST-UUID"
        getReq.spaceUUIDLen = mach_msg_type_number_t(uuidStr.utf8.count)
        withUnsafeMutableBytes(of: &getReq.spaceUUID) { bytes in
            let utf8 = uuidStr.utf8CString
            for i in 0..<utf8.count {
                bytes[i] = UInt8(bitPattern: utf8[i])
            }
        }

        var reply = OmniMIGGetDesktopReply()
        let kr = withUnsafeMutablePointer(to: &getReq) { inPtr in
            withUnsafeMutablePointer(to: &reply) { outPtr in
                OmniBridge_SendDockRPCWithPayload(
                    serverPort,
                    0,
                    inPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    mach_msg_size_t(MemoryLayout<OmniMIGGetDesktopRequest>.size),
                    outPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    mach_msg_size_t(MemoryLayout<OmniMIGGetDesktopReply>.size),
                    1000
                )
            }
        }

        #expect(kr == KERN_SUCCESS)
        #expect(reply.head.msgh_id == 96647)
        #expect((reply.head.msgh_bits & MACH_MSGH_BITS_COMPLEX) != 0)
        #expect(reply.body.msgh_descriptor_count == 1)

        if let addr = reply.path_desc.address {
            let path = String(cString: addr.assumingMemoryBound(to: CChar.self))
            #expect(path == customPath)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: addr)), vm_size_t(reply.path_desc.size))
        }

        await server.stop()
    }

    // =========================================================================
    // MARK: - 2. WindowTransaction Batching End-to-End Integration Tests
    // =========================================================================

    @Test("WindowTransaction: Complex Atomic Batching Across All Mutation Primitives")
    func testWindowTransactionAtomicBatching() throws {
        let conn = WindowServerConnection.current
        #expect(conn.isActive == true)

        let wid1: UInt32 = 1001
        let wid2: UInt32 = 1002
        let wid3: UInt32 = 1003

        try conn.withTransaction(synchronous: false) { ctx in
            // 1. Transforms
            ctx.setTransform(wid: wid1, transform: CGAffineTransform(scaleX: 0.8, y: 0.8))
            ctx.setTransform(wid: wid2, transform: CGAffineTransform(translationX: 100, y: 50))
            ctx.setTransform(wid: wid3, transform: .identity)

            // 2. Alphas (including boundary conditions)
            ctx.setAlpha(wid: wid1, alpha: 0.9)
            ctx.setAlpha(wid: wid2, alpha: -0.5) // Clamped to 0.0
            ctx.setAlpha(wid: wid3, alpha: 2.0)  // Clamped to 1.0

            // 3. Locked Bounds
            ctx.setLockedBounds(wid: wid1, bounds: CGRect(x: 50, y: 50, width: 800, height: 600))
            ctx.setLockedBounds(wid: wid2, bounds: CGRect(x: 900, y: 50, width: 900, height: 600))

            // 4. Window Ordering
            ctx.order(wid: wid1, mode: .orderAbove, relativeTo: wid2)
            ctx.order(wid: wid2, mode: .orderBelow, relativeTo: wid3)
            ctx.order(wid: wid3, mode: .orderIn)

            // 5. System Level
            ctx.setSystemLevel(wid: wid1, level: 0)  // Normal
            ctx.setSystemLevel(wid: wid2, level: 3)  // Floating

            // 6. Space Assignment
            ctx.moveWindows([wid1, wid2], toSpace: 1)
        }
    }

    @Test("WindowTransaction: Explicit Throwing Variants Propagate Successfully")
    func testWindowTransactionThrowingVariants() throws {
        let conn = WindowServerConnection.current

        try conn.withTransaction(synchronous: false) { ctx in
            try ctx.setTransformThrowing(wid: 501, transform: CGAffineTransform(rotationAngle: .pi / 4))
            try ctx.setAlphaThrowing(wid: 501, alpha: 0.75)
            try ctx.setLockedBoundsThrowing(wid: 501, bounds: CGRect(x: 100, y: 100, width: 640, height: 480))
            try ctx.orderWindowThrowing(wid: 501, mode: .orderIn)
            try ctx.setSystemLevelThrowing(wid: 501, level: 0)
            try ctx.moveWindowThrowing(wid: 501, toSpace: 1)
            try ctx.checkError()
        }
    }

    @Test("WindowTransaction: Synchronous Frame Commit Flag")
    func testWindowTransactionSynchronousCommit() throws {
        let conn = WindowServerConnection.current
        var executed = false

        try conn.withTransaction(synchronous: true) { ctx in
            ctx.setAlpha(wid: 601, alpha: 1.0)
            ctx.order(wid: 601, mode: .orderOut)
            executed = true
        }

        #expect(executed == true)
    }

    // =========================================================================
    // MARK: - 3. Space Management & Switching Integration Tests
    // =========================================================================

    @Test("SpaceManager: Comprehensive Display Spaces Live Inspection")
    func testSpaceManagerLiveDisplaySpaces() throws {
        let sm = SpaceManager()
        let displays = try sm.getDisplaySpaces()

        #expect(!displays.isEmpty, "At least one active display space must be reported")

        for display in displays {
            #expect(!display.uuid.isEmpty)
            #expect(display.bounds.width > 0)
            #expect(display.bounds.height > 0)
            #expect(!display.spaces.isEmpty)

            // Verify spaces inside display
            var foundActive = false
            for space in display.spaces {
                #expect(space.id > 0)
                #expect(space.displayUUID == display.uuid)
                if space.isCurrent {
                    foundActive = true
                    #expect(space.id == display.currentSpaceID)
                }
            }
            #expect(foundActive == true, "Display must identify an active space")
        }
    }

    @Test("SpaceManager: Batch Move Windows to Space")
    func testSpaceManagerBatchMove() throws {
        let sm = SpaceManager()
        let activeSID = sm.getActiveSpaceID()
        #expect(activeSID > 0)

        // Moving windows to active space should commit cleanly
        try sm.moveWindows([901, 902, 903], toSpace: activeSID)
        try sm.moveWindow(904, toSpace: activeSID)
    }

    @Test("SpaceManager: Complex Display Dictionary Parsing Edge Cases")
    func testSpaceManagerDictionaryParserEdgeCases() throws {
        let dict: [[String: Any]] = [
            [
                "Display Identifier": "Display-A",
                "Current Space": ["id64": 10],
                "Spaces": [
                    ["id64": 10, "type": 0, "ManagedSpaceID": 1, "uuid": "SPACE-UUID-1"],
                    ["id64": 20, "type": 2, "ManagedSpaceID": 2], // Fullscreen space
                    ["id64": -5, "type": 0], // Malformed negative id, should be filtered
                    ["id64": 3.1415]         // Float id, should be filtered
                ],
                "id": 101,
                "bounds": ["X": 0.0, "Y": 0.0, "Width": 2560.0, "Height": 1440.0]
            ],
            [
                "Display Identifier": "Display-B",
                "Current Space": ["id64": 30],
                "Spaces": [
                    ["id64": 30, "type": 0, "ManagedSpaceID": 3]
                ],
                "id": 102,
                "bounds": ["x": 2560.0, "y": 0.0, "width": 1920.0, "height": 1080.0] // Lowercase keys
            ]
        ]

        let parsed = try SpaceManager.parseDisplaySpaces(dict)
        #expect(parsed.count == 2)

        // Display A
        #expect(parsed[0].uuid == "Display-A")
        #expect(parsed[0].currentSpaceID == 10)
        #expect(parsed[0].bounds == CGRect(x: 0, y: 0, width: 2560, height: 1440))
        #expect(parsed[0].spaces.count == 2) // Negative and float filtered out
        #expect(parsed[0].spaces[0].uuid == "SPACE-UUID-1")
        #expect(parsed[0].spaces[1].type == .fullscreen)

        // Display B
        #expect(parsed[1].uuid == "Display-B")
        #expect(parsed[1].currentSpaceID == 30)
        #expect(parsed[1].bounds == CGRect(x: 2560, y: 0, width: 1920, height: 1080))
        #expect(parsed[1].spaces.count == 1)
    }

    // =========================================================================
    // MARK: - 4. Watchdog Supervisor & Fail-Safe Recovery Tests
    // =========================================================================

    @Test("WatchdogSupervisor: Clean Exit Process Handling")
    func testWatchdogCleanExit() async throws {
        let supervisor = WatchdogSupervisor(config: WatchdogConfig(
            autoRestart: false,
            restoreDockOnAbnormalExit: true,
            restoreDockOnCleanExit: false,
            dryRun: true
        ))

        // Monitor a mock clean process (runs /bin/echo)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/echo")
        proc.arguments = ["OmniBlack Clean Test"]
        try proc.run()

        let reason = await supervisor.superviseProcess(proc)
        #expect(reason.isClean == true)
        #expect(reason == .cleanExit(code: 0))

        let restarted = await supervisor.handleTermination(reason)
        #expect(restarted == false)

        let history = await supervisor.recoveryHistory
        #expect(history.contains(.cleanExitAcknowledged))
    }

    @Test("WatchdogSupervisor: Abnormal Exit Triggers Recovery Actions")
    func testWatchdogAbnormalExit() async throws {
        let supervisor = WatchdogSupervisor(config: WatchdogConfig(
            autoRestart: false,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        ))

        // Monitor a process that exits with code 42
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", "exit 42"]
        try proc.run()

        let reason = await supervisor.superviseProcess(proc)
        #expect(reason.isClean == false)
        #expect(reason == .abnormalExit(code: 42))

        let restarted = await supervisor.handleTermination(reason)
        #expect(restarted == false)

        let history = await supervisor.recoveryHistory
        #expect(history.contains(.machPortsRecovered(success: true)))
        #expect(history.contains(.restoredDock(success: true)))
    }

    @Test("WatchdogSupervisor: Signal Termination Detection")
    func testWatchdogSignalTermination() async throws {
        let supervisor = WatchdogSupervisor(config: WatchdogConfig(
            autoRestart: false,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        ))

        // Monitor a process that is terminated via SIGKILL
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sleep")
        proc.arguments = ["60"]
        try proc.run()

        // Send SIGKILL
        kill(proc.processIdentifier, SIGKILL)

        let reason = await supervisor.superviseProcess(proc)
        #expect(reason.isClean == false)
        if case .uncaughtSignal(let sig, let name) = reason {
            #expect(sig == SIGKILL)
            #expect(name.contains("SIGKILL"))
        } else {
            #expect(Bool(false), "Expected uncaughtSignal termination reason")
        }

        _ = await supervisor.handleTermination(reason)
        let history = await supervisor.recoveryHistory
        #expect(history.contains(.restoredDock(success: true)))
    }

    @Test("WatchdogSupervisor: Auto-Restart Budget and Exhaustion")
    func testWatchdogAutoRestartBudgetExhaustion() async {
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 2,
            restartWindowSeconds: 10.0,
            initialBackoffSeconds: 0.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        )
        let supervisor = WatchdogSupervisor(config: config)

        // Simulate crash 1
        let restarted1 = await supervisor.handleTermination(.abnormalExit(code: 1))
        #expect(restarted1 == true)

        // Simulate crash 2
        let restarted2 = await supervisor.handleTermination(.abnormalExit(code: 1))
        #expect(restarted2 == true)

        // Simulate crash 3 (budget of 2 exhausted)
        let restarted3 = await supervisor.handleTermination(.abnormalExit(code: 1))
        #expect(restarted3 == false)

        let history = await supervisor.recoveryHistory
        #expect(history.contains(.exhaustedRetries(totalAttempts: 2)))
        #expect(history.contains(.restoredDock(success: true)))
    }

    @Test("FailSafeRecovery: Mach Port Service Probing and Port Recovery")
    func testFailSafeMachProbingAndRecovery() {
        // Probe com.apple.dock.server (active under live macOS, or error code)
        let status = FailSafeRecovery.probeMachService(DOCK_SERVICE_NAME)
        #expect(status == KERN_SUCCESS || status == KERN_NAME_EXISTS || status == BOOTSTRAP_UNKNOWN_SERVICE)

        // Recover dead / dummy port
        let dummyPort = OmniBridge_AllocateReceivePort()
        #expect(dummyPort != 0)
        let recStatus = FailSafeRecovery.recoverMachPort("test.service", port: dummyPort)
        #expect(recStatus == KERN_SUCCESS)
    }

    @Test("FailSafeRecovery: Bootstrap Named Service Recovery With Null Port")
    func testFailSafeNamedServiceRecoveryWithNullPort() {
        // Recovering with port 0 must perform bootstrap lookup and handle service cleanly
        let status = FailSafeRecovery.recoverMachPort("com.apple.dock.server", port: 0)
        #expect(status == KERN_SUCCESS)

        let statusNonexistent = FailSafeRecovery.recoverMachPort("org.omniblack.nonexistent.service.test", port: 0)
        #expect(statusNonexistent == KERN_SUCCESS)
    }

    @Test("MachDockServer: Ephemeral Reply Port Handling When Reply Port is NULL")
    func testMachRPCEphemeralReplyPort() async throws {
        let server = MachDockServer()
        try await server.start()
        let serverPort = await server.serverPort
        #expect(serverPort != 0)

        var reply = OmniMIGGetRectReply()

        // Send RPC with replyPort = 0 (ephemeral auto-allocated reply port)
        let kr = withUnsafeMutablePointer(to: &reply) { repPtr in
            repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { headerPtr in
                OmniBridge_SendDockRPC(
                    serverPort,
                    0, // Ephemeral reply port
                    96519,
                    headerPtr,
                    mach_msg_size_t(MemoryLayout<OmniMIGGetRectReply>.size),
                    1000
                )
            }
        }

        #expect(kr == KERN_SUCCESS)
        #expect(reply.head.msgh_id == 96619)
        #expect(reply.retCode == KERN_SUCCESS)
        #expect(reply.rect == CGRect.zero)

        await server.stop()
    }

    @Test("WatchdogSupervisor: Full Supervisor Loop Survives Rapid Crashes Until Budget Exhaustion")
    func testWatchdogSupervisorFullLoopCrashBudget() async throws {
        let maxRetries = 3
        let supervisor = WatchdogSupervisor(config: WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 42"],
            autoRestart: true,
            maxRestarts: maxRetries,
            restartWindowSeconds: 30.0,
            initialBackoffSeconds: 0.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        ))

        let finalExitCode = await supervisor.runSupervisorLoop()
        #expect(finalExitCode == 42, "Supervisor must exit with child's abnormal exit code upon budget exhaustion")

        let history = await supervisor.recoveryHistory
        let restarts = history.filter {
            if case .restarted = $0 { return true }
            return false
        }
        #expect(restarts.count == maxRetries, "Must have attempted exactly \(maxRetries) restarts before stopping")
        #expect(history.contains(.exhaustedRetries(totalAttempts: maxRetries)))
        #expect(history.contains(.restoredDock(success: true)))
    }

    @Test("WatchdogSupervisor: Asynchronous Signal Clean Shutdown Without Deadlock")
    func testWatchdogSupervisorCleanShutdownViaSignal() async throws {
        let supervisor = WatchdogSupervisor(config: WatchdogConfig(
            daemonPath: "/bin/sleep",
            daemonArguments: ["30"],
            autoRestart: true,
            maxRestarts: 3,
            restoreDockOnCleanExit: true,
            dryRun: true
        ))

        // Launch the supervisor loop in an asynchronous background Task
        let loopTask = Task {
            await supervisor.runSupervisorLoop()
        }

        // Allow daemon process time to spawn
        try await Task.sleep(nanoseconds: 50_000_000) // 50ms

        // Trigger clean shutdown while process is sleeping
        await supervisor.requestCleanShutdown()

        let exitCode = await loopTask.value
        #expect(exitCode == 0, "Clean shutdown must return exit code 0")

        let lastReason = await supervisor.lastTerminationReason
        #expect(lastReason?.isClean == true, "Termination reason must be classified as clean during requested shutdown")
    }

    @Test("WatchdogSupervisor: Launch Failure Triggers Recovery and Returns Code 1")
    func testWatchdogSupervisorLaunchFailure() async {
        let supervisor = WatchdogSupervisor(config: WatchdogConfig(
            daemonPath: "/nonexistent/omniblack/daemon/binary",
            daemonArguments: [],
            autoRestart: true,
            initialBackoffSeconds: 0.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        ))

        let code = await supervisor.runSupervisorLoop()
        #expect(code == 1, "Supervisor must exit with code 1 when binary fails to launch")

        let history = await supervisor.recoveryHistory
        #expect(history.contains(.restoredDock(success: true)))
    }

    @Test("FailSafeRecovery: Signal Name Translation")
    func testSignalNameTranslation() {
        #expect(FailSafeRecovery.signalName(for: SIGSEGV).contains("SIGSEGV"))
        #expect(FailSafeRecovery.signalName(for: SIGBUS).contains("SIGBUS"))
        #expect(FailSafeRecovery.signalName(for: SIGABRT).contains("SIGABRT"))
        #expect(FailSafeRecovery.signalName(for: SIGILL).contains("SIGILL"))
        #expect(FailSafeRecovery.signalName(for: SIGKILL).contains("SIGKILL"))
        #expect(FailSafeRecovery.signalName(for: SIGTERM).contains("SIGTERM"))
        #expect(FailSafeRecovery.signalName(for: SIGINT).contains("SIGINT"))
        #expect(FailSafeRecovery.signalName(for: 999).contains("Signal 999"))
    }
}
