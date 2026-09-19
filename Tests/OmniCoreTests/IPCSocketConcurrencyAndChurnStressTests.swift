import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Milestone M6: IPC Socket Concurrency, Slow Client & Churn Stress", .serialized)
struct IPCSocketConcurrencyAndChurnStressTests {

    private func makeTemporarySocketPath() -> String {
        let uniqueID = UUID().uuidString.prefix(8)
        let dir = "/tmp/omniblack_stress_\(uniqueID)"
        return "\(dir)/omniblack_\(uniqueID).sock"
    }

    private func makeConfiguredWindowManager() -> LiveWindowManager {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let w1 = WindowInfo(id: 101, owningPID: 1000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Xcode")
        let w2 = WindowInfo(id: 102, owningPID: 1001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "Terminal")
        let w3 = WindowInfo(id: 103, owningPID: 1002, level: 0, bounds: CGRect(x: 100, y: 100, width: 400, height: 300), title: "Notes")

        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowCreated(window: w3)
        wm.handleWindowFocused(windowID: 101)
        return wm
    }

    // MARK: - 1. High-Concurrency Client Bursts (20+ simultaneous clients)

    @Test("Concurrency Burst: 30 simultaneous clients issuing diverse commands in parallel via TaskGroup")
    func testThirtySimultaneousDiverseClientsBurst() async throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        final class CallbackTracker: @unchecked Sendable {
            private let lock = NSLock()
            var overviewCount = 0
            var configReloadCount = 0
            var borderUpdateCount = 0

            func incOverview() { lock.lock(); defer { lock.unlock() }; overviewCount += 1 }
            func incConfig() { lock.lock(); defer { lock.unlock() }; configReloadCount += 1 }
            func incBorder() { lock.lock(); defer { lock.unlock() }; borderUpdateCount += 1 }
        }

        let tracker = CallbackTracker()
        server.onOverviewToggle = { tracker.incOverview() }
        server.onConfigReload = { tracker.incConfig() }
        server.onFullBorderUpdate = { _, _, _, _ in tracker.incBorder() }

        try server.start()
        defer { server.stop() }

        let clientCount = 30
        let commands = [
            "ping",
            "get_state",
            "focus right",
            "focus 101",
            "swap right",
            "move left",
            "toggle_floating",
            "toggle_fullscreen",
            "cycle_tab",
            "select_tab",
            "toggle_overview",
            "reload_config",
            "set_border --width 4.0 --color #ff00ff --radius 12.0",
            "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}",
            "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"get_state\"}",
            "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"focus\",\"params\":{\"direction\":\"left\"}}",
            "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"swap\",\"params\":{\"targetID\":102}}",
            "{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"toggle_fullscreen\"}",
            "{\"jsonrpc\":\"2.0\",\"id\":6,\"method\":\"reload_config\"}",
            "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"set_border\",\"params\":{\"width\":2.5}}"
        ]

        let results = try await withThrowingTaskGroup(of: (Int, String).self) { group in
            for i in 0..<clientCount {
                let cmd = commands[i % commands.count]
                group.addTask {
                    let response = try IPCSocketClient.send(command: cmd, socketPath: sockPath, timeoutSeconds: 5.0)
                    return (i, response)
                }
            }

            var received: [(Int, String)] = []
            for try await item in group {
                received.append(item)
            }
            return received
        }

        #expect(results.count == clientCount)
        for (i, resp) in results {
            #expect(!resp.isEmpty)
            #expect(resp.contains("\"status\":\"ok\"") || resp.contains("\"status\":\"noop\"") || resp.contains("\"result\"") || resp.contains("\"code\":-32602"), "Command \(commands[i % commands.count]) produced: \(resp)")
        }

        // Verify server remains responsive after burst
        let postPing = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 2.0)
        #expect(postPing.contains("\"pong\""))
    }

    // MARK: - 2. Slow Client & DoS Resilience

    @Test("DoS Resilience: Stalled client connecting without sending data does NOT block active clients")
    func testSlowClientDoesNotBlockActiveClients() async throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)

        try server.start()
        defer { server.stop() }

        // 1. Establish a hanging connection using low-level socket API that sends nothing
        let slowFD = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(slowFD >= 0)
        defer { close(slowFD) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = sockPath.utf8CString
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBytes { src in
                raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif

        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(slowFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(connectResult == 0, "Slow client should successfully connect")

        // 2. While the slow client is holding the connection open without sending bytes,
        // send an active request from an honest client. It MUST complete immediately.
        let startTime = CFAbsoluteTimeGetCurrent()
        let response = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 1.0)
        let elapsed = CFAbsoluteTimeGetCurrent() - startTime

        #expect(response.contains("\"pong\""))
        #expect(elapsed < 0.25, "Active client should respond within sub-second time despite stalled client")

        // 3. Close the slow client cleanly
        close(slowFD)
    }

    @Test("DoS Resilience: Multiple simultaneous hanging clients do not starve normal traffic")
    func testMultipleHangingClientsDoNotExhaustServer() async throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        var hangingFDs: [Int32] = []
        defer {
            for fd in hangingFDs { close(fd) }
        }

        // Connect 5 slow clients and leave them hanging
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = sockPath.utf8CString
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBytes { src in
                raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif

        for _ in 0..<5 {
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            #expect(fd >= 0)
            let res = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            #expect(res == 0)
            hangingFDs.append(fd)
        }

        // Verify normal traffic can execute complex state serialization concurrently
        let stateResp = try IPCSocketClient.send(command: "get_state", socketPath: sockPath, timeoutSeconds: 1.0)
        let state = try JSONDecoder().decode(SystemStateResponse.self, from: stateResp.data(using: .utf8)!)
        #expect(state.status == "ok")
        #expect(state.managedCount == 3)
    }

    // MARK: - 3. Rapid Connect / Write / Disconnect Churn Cycles (100+ cycles)

    @Test("Churn: 120 consecutive rapid connect, write, and disconnect cycles")
    func testOneHundredTwentyRapidSequentialCycles() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        let cycleCount = 120
        let start = CFAbsoluteTimeGetCurrent()

        for i in 0..<cycleCount {
            let cmd = (i % 3 == 0) ? "ping" : ((i % 3 == 1) ? "focus right" : "get_state")
            let resp = try IPCSocketClient.send(command: cmd, socketPath: sockPath, timeoutSeconds: 1.0)
            #expect(resp.contains("\"status\":"))
        }

        let totalTime = CFAbsoluteTimeGetCurrent() - start
        let perOp = (totalTime / Double(cycleCount)) * 1000.0
        #expect(totalTime < 5.0, "120 cycles took \(totalTime)s (\(perOp) ms/op)")
    }

    @Test("Churn: Parallel rapid churn across 5 concurrent workers executing 25 cycles each (125 total)")
    func testParallelRapidChurnAcrossWorkers() async throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)

        try server.start()
        defer { server.stop() }

        let workerCount = 5
        let cyclesPerWorker = 25

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<workerCount {
                group.addTask {
                    for _ in 0..<cyclesPerWorker {
                        let resp = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 2.0)
                        #expect(resp.contains("\"pong\""))
                    }
                }
            }
            try await group.waitForAll()
        }

        // Verify socket remains healthy and functional
        let ping = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 1.0)
        #expect(ping.contains("\"pong\""))
    }

    // MARK: - 4. Stale Socket Detection & Active Daemon Collision

    @Test("Stale Socket: Non-blocking probe distinguishes active live daemon vs dead process socket")
    func testStaleSocketProbeDistinguishesLiveDaemonVsDeadProcess() throws {
        let sockPath = makeTemporarySocketPath()

        // Phase A: Start Server 1 (Live daemon)
        let server1 = IPCSocketServer(socketPath: sockPath)
        try server1.start()
        #expect(FileManager.default.fileExists(atPath: sockPath))

        // Phase B: Server 2 attempts to start on the same path -> MUST fail with EADDRINUSE
        let server2 = IPCSocketServer(socketPath: sockPath)
        #expect(throws: POSIXError.self) {
            try server2.start()
        }

        // Verify Server 1 is unharmed and still serving
        let resp1 = try IPCSocketClient.send(command: "ping", socketPath: sockPath)
        #expect(resp1.contains("\"pong\""))

        // Phase C: Simulate a dead process crash.
        // We close the server FD without calling stop() (which unlinks).
        // This leaves an orphaned/dead socket file on disk.
        server1.stop()
        // Re-create a dead socket file: bind a socket and close it without unlinking
        let deadFD = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = sockPath.utf8CString
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBytes { src in
                raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(deadFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(bindRes == 0)
        close(deadFD) // Socket is closed, but file remains on disk!

        #expect(FileManager.default.fileExists(atPath: sockPath), "Dead socket file must exist on disk")

        // Phase D: New server starts over the dead socket. Probe connect should fail (ECONNREFUSED),
        // cleanly unlink the dead file, and bind successfully!
        let server3 = IPCSocketServer(socketPath: sockPath)
        try server3.start()
        defer { server3.stop() }

        let resp3 = try IPCSocketClient.send(command: "ping", socketPath: sockPath)
        #expect(resp3.contains("\"pong\""))
    }

    @Test("Stale Socket: Starting server over regular/corrupted non-socket file cleans up and rebinds")
    func testStartupOverCorruptedNonSocketFile() throws {
        let sockPath = makeTemporarySocketPath()
        let dir = URL(fileURLWithPath: sockPath).deletingLastPathComponent().path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

        // Write arbitrary text data to the file path
        let dummyData = "corrupted non-socket file content".data(using: .utf8)!
        try dummyData.write(to: URL(fileURLWithPath: sockPath))
        #expect(FileManager.default.fileExists(atPath: sockPath))

        let server = IPCSocketServer(socketPath: sockPath)
        try server.start()
        defer { server.stop() }

        let resp = try IPCSocketClient.send(command: "ping", socketPath: sockPath)
        #expect(resp.contains("\"pong\""))
    }

    // MARK: - 5. Crash Recovery & Signal Handling (SO_NOSIGPIPE)

    @Test("Signal Handling: SO_NOSIGPIPE prevents broken pipe crashes when client abruptly disconnects mid-response")
    func testAbruptClientDisconnectDoesNotCrashServerViaSIGPIPE() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = sockPath.utf8CString
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBytes { src in
                raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif

        // Repeat abrupt disconnect 25 times: connect, write large request, immediately close fd
        for _ in 0..<25 {
            let clientFD = socket(AF_UNIX, SOCK_STREAM, 0)
            #expect(clientFD >= 0)

            var nosigpipe: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

            let connRes = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    connect(clientFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            #expect(connRes == 0)

            // Send command requesting large payload (get_state)
            let cmd = "get_state\n"
            _ = write(clientFD, cmd, cmd.utf8.count)

            // Immediately close or shutdown the client socket without reading!
            // When the server attempts to write the response into clientFD,
            // the kernel would trigger SIGPIPE unless SO_NOSIGPIPE is set.
            close(clientFD)
        }

        // Allow any asynchronous in-flight worker writes to finish
        usleep(50_000)

        // Verify the server process did NOT crash and continues to process incoming requests
        let testPing = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 2.0)
        #expect(testPing.contains("\"pong\""))

        let testState = try IPCSocketClient.send(command: "get_state", socketPath: sockPath, timeoutSeconds: 2.0)
        #expect(testState.contains("\"status\":\"ok\""))
    }

    @Test("DoS & Timing Defect: Client writing after small delay within 2.0s SO_RCVTIMEO window must NOT be disconnected with broken pipe (EPIPE)")
    func testDelayedClientWriteWithinTimeoutWindow() throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)

        try server.start()
        defer { server.stop() }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = sockPath.utf8CString
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBytes { src in
                raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif

        let clientFD = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(clientFD >= 0)
        defer { close(clientFD) }

        var nosigpipe: Int32 = 1
        setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

        let connRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(clientFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(connRes == 0)

        // Delay 50ms (well within the configured 2.0-second SO_RCVTIMEO)
        usleep(50_000)

        // Attempt to write command
        let cmd = "ping\n"
        let writeRes = write(clientFD, cmd, cmd.utf8.count)
        let writeErr = errno

        // If clientFD inherits O_NONBLOCK from serverFD, handleClient calls read() immediately,
        // gets EAGAIN, and closes the connection. The client write then fails with EPIPE (32).
        #expect(writeRes > 0, "Write failed with errno \(writeErr) (EPIPE=\(EPIPE)); server prematurely closed connection because clientFD inherited O_NONBLOCK ignoring SO_RCVTIMEO")

        var buffer = [UInt8](repeating: 0, count: 1024)
        let readRes = read(clientFD, &buffer, buffer.count)
        #expect(readRes > 0)
        let resp = String(decoding: buffer.prefix(max(0, readRes)), as: UTF8.self)
        #expect(resp.contains("\"pong\""))
    }
}

