import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone M6 Challenger: Empirical Socket Concurrency & Stress Harness", .serialized)
struct IPCSocketEmpiricalChallengerStressTests {

    private func makeTemporarySocketPath() -> String {
        let uniqueID = UUID().uuidString.prefix(8)
        let dir = "/tmp/omniblack_challenger_\(uniqueID)"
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

    // MARK: - 1. Delayed Client Writes & Zero EPIPE Proof

    @Test("Delayed Writes: Multiple delay intervals (10ms, 50ms, 150ms, 300ms, 600ms, 1200ms) block properly without EPIPE")
    func testVaryingClientWriteDelaysWithinTimeoutWindow() throws {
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

        let delaysMicros: [useconds_t] = [10_000, 50_000, 150_000, 300_000, 600_000, 1_200_000]

        for delay in delaysMicros {
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            #expect(fd >= 0)

            var nosigpipe: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

            let connRes = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            #expect(connRes == 0, "Failed to connect for delay \(delay)us")

            // Sleep client side before writing
            usleep(delay)

            let cmd = "ping\n"
            let written = write(fd, cmd, cmd.utf8.count)
            let writeErr = errno

            #expect(written > 0, "Write failed with errno \(writeErr) (EPIPE=\(EPIPE)) for delay \(delay)us")
            #expect(writeErr != EPIPE, "EPIPE occurred for delay \(delay)us")

            var buffer = [UInt8](repeating: 0, count: 1024)
            let bytesRead = read(fd, &buffer, buffer.count)
            #expect(bytesRead > 0)
            let resp = String(decoding: buffer.prefix(max(0, bytesRead)), as: UTF8.self)
            #expect(resp.contains("\"pong\""))

            close(fd)
        }
    }

    @Test("Delayed Writes: 50 concurrent clients all delaying 50ms before writing achieve 100% success with zero EPIPE")
    func testFiftyConcurrentDelayedClientsBurst() async throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        let clientCount = 50

        let results = try await withThrowingTaskGroup(of: (Int, Bool, String).self) { group in
            for i in 0..<clientCount {
                group.addTask {
                    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
                    guard fd >= 0 else { return (i, false, "socket() failed") }
                    defer { close(fd) }

                    var nosigpipe: Int32 = 1
                    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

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

                    let connRes = withUnsafePointer(to: &addr) { ptr in
                        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                            connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
                        }
                    }
                    guard connRes == 0 else { return (i, false, "connect() failed: \(errno)") }

                    // Staggered delay: between 20ms and 80ms
                    let sleepUs = useconds_t(20_000 + (i % 7) * 10_000)
                    usleep(sleepUs)

                    let cmd = (i % 2 == 0) ? "ping\n" : "get_state\n"
                    let written = write(fd, cmd, cmd.utf8.count)
                    let writeErr = errno
                    if written <= 0 {
                        return (i, false, "write error: \(writeErr) (EPIPE=\(writeErr == EPIPE))")
                    }

                    var buffer = [UInt8](repeating: 0, count: 16384)
                    let bytesRead = read(fd, &buffer, buffer.count)
                    if bytesRead <= 0 {
                        return (i, false, "read error: \(errno)")
                    }

                    let resp = String(decoding: buffer.prefix(bytesRead), as: UTF8.self)
                    return (i, true, resp)
                }
            }

            var list: [(Int, Bool, String)] = []
            for try await item in group {
                list.append(item)
            }
            return list
        }

        #expect(results.count == clientCount)
        let successCount = results.filter { $0.1 }.count
        #expect(successCount == clientCount, "Only \(successCount)/\(clientCount) succeeded. Failures: \(results.filter { !$0.1 })")
    }

    // MARK: - 2. Timeout Enforcement

    @Test("Timeout: Client idling past 2.0s SO_RCVTIMEO is disconnected cleanly without crashing server")
    func testClientTimeoutEnforcementAfterTwoSeconds() throws {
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

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(fd >= 0)
        defer { close(fd) }

        var nosigpipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

        let connRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(connRes == 0)

        // Sleep 2.3 seconds (server SO_RCVTIMEO is 2.0s)
        usleep(2_300_000)

        // Server should have timed out its read() and closed fd.
        // Attempting to read from client socket should return 0 (EOF) or ECONNRESET
        var buf = [UInt8](repeating: 0, count: 128)
        let readRes = read(fd, &buf, buf.count)
        #expect(readRes <= 0, "Expected server to have closed connection after timeout, got readRes=\(readRes)")

        // Server must remain completely functional for active clients
        let pingResp = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 1.0)
        #expect(pingResp.contains("\"pong\""))
    }

    // MARK: - 3. 120-Cycle Churn Verification

    @Test("Churn: Exactly 120 rapid sequential cycles achieve 100% success rate with zero connection drops")
    func testExactOneHundredTwentySequentialChurnCycles() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        var successCount = 0
        let totalCycles = 120

        for i in 0..<totalCycles {
            let cmd: String
            switch i % 4 {
            case 0: cmd = "ping"
            case 1: cmd = "focus 101"
            case 2: cmd = "swap 102"
            default: cmd = "get_state"
            }

            let response = try IPCSocketClient.send(command: cmd, socketPath: sockPath, timeoutSeconds: 2.0)
            if response.contains("\"status\":") {
                successCount += 1
            }
        }

        #expect(successCount == totalCycles, "Success rate was \(successCount)/\(totalCycles)")
    }

    // MARK: - 4. High-Concurrency Client Bursts (40+ simultaneous clients across background tasks)

    @Test("High Concurrency: 40 simultaneous clients issuing diverse JSON-RPC commands concurrently")
    func testFortySimultaneousDiverseClientsBurst() async throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        let clientCount = 40
        let commands = [
            "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}",
            "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"get_state\"}",
            "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"focus\",\"params\":{\"direction\":\"right\"}}",
            "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"focus\",\"params\":{\"targetID\":101}}",
            "{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"toggle_fullscreen\"}",
            "{\"jsonrpc\":\"2.0\",\"id\":6,\"method\":\"toggle_floating\"}",
            "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"select_tab\",\"params\":{\"index\":0}}",
            "{\"jsonrpc\":\"2.0\",\"id\":8,\"method\":\"cycle_tab\",\"params\":{\"forward\":true}}"
        ]

        let results = try await withThrowingTaskGroup(of: (Int, String).self) { group in
            for i in 0..<clientCount {
                let cmd = commands[i % commands.count]
                group.addTask {
                    let resp = try IPCSocketClient.send(command: cmd, socketPath: sockPath, timeoutSeconds: 3.0)
                    return (i, resp)
                }
            }

            var res: [(Int, String)] = []
            for try await item in group {
                res.append(item)
            }
            return res
        }

        #expect(results.count == clientCount)
        for (_, resp) in results {
            #expect(!resp.isEmpty)
            #expect(resp.contains("\"jsonrpc\":\"2.0\""))
            #expect(resp.contains("\"result\"") || resp.contains("\"status\"") || resp.contains("\"code\":-32602"))
        }

        // Post-burst check
        let finalPing = try IPCSocketClient.send(command: "ping", socketPath: sockPath)
        #expect(finalPing.contains("\"pong\""))
    }

    // MARK: - 5. Slow Clients & DoS Resilience

    @Test("DoS Defense: Stalled slow clients do not block fast clients")
    func testStalledSlowClientsDoNotBlockConcurrentFastClients() async throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        var hangingSockets: [Int32] = []
        defer {
            for fd in hangingSockets { close(fd) }
        }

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

        // Connect 8 slow clients that send nothing
        for _ in 0..<8 {
            let sfd = socket(AF_UNIX, SOCK_STREAM, 0)
            #expect(sfd >= 0)
            let connRes = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    connect(sfd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            #expect(connRes == 0)
            hangingSockets.append(sfd)
        }

        // Simultaneously execute 20 fast requests in parallel
        let fastCount = 20
        let fastResponses = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<fastCount {
                group.addTask {
                    let start = CFAbsoluteTimeGetCurrent()
                    let resp = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 1.0)
                    let duration = CFAbsoluteTimeGetCurrent() - start
                    #expect(duration < 0.5, "Fast client took too long: \(duration)s")
                    return resp
                }
            }

            var list: [String] = []
            for try await item in group {
                list.append(item)
            }
            return list
        }

        #expect(fastResponses.count == fastCount)
        for resp in fastResponses {
            #expect(resp.contains("\"pong\""))
        }
    }
}
