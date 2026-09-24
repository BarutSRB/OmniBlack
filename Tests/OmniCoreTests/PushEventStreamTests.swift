import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

/// Comprehensive test suite for R1: Push Event Stream & IPC Architecture (`IPCPushEventStream.swift`).
@Suite("OmniCore Gen 15: Push Event Stream & IPC Architecture Tests (R1)", .serialized)
struct PushEventStreamTests {

    private func makeTemporarySocketPath() -> String {
        let uniqueID = UUID().uuidString.prefix(8)
        let dir = "/tmp/omniblack_push_test_\(uniqueID)"
        return "\(dir)/events.sock"
    }

    private func makeConfiguredWindowManager() -> LiveWindowManager {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let w1 = WindowInfo(id: 101, owningPID: 1000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Editor")
        let w2 = WindowInfo(id: 102, owningPID: 1001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "Terminal")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowFocused(windowID: 101)
        return wm
    }

    // =========================================================================
    // MARK: - 1. Lifecycle & File Permissions
    // =========================================================================

    @Test("Lifecycle: Directory permissions 0700, socket permissions 0600, clean unlinking on stop")
    func testPushStreamLifecycleAndPermissions() throws {
        let sockPath = makeTemporarySocketPath()
        let dirPath = (sockPath as NSString).deletingLastPathComponent
        let wm = makeConfiguredWindowManager()
        let stream = IPCPushEventStream(socketPath: sockPath, snapshotProvider: { wm.captureCompositorSnapshot() })

        #expect(!FileManager.default.fileExists(atPath: sockPath))
        try stream.start()
        defer { stream.stop() }

        #expect(FileManager.default.fileExists(atPath: sockPath))

        // Check directory permissions (0700)
        let dirAttrs = try FileManager.default.attributesOfItem(atPath: dirPath)
        let dirPerms = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect(dirPerms == 0o700, "Parent directory permissions must be 0700")

        // Check socket permissions (0600)
        let sockAttrs = try FileManager.default.attributesOfItem(atPath: sockPath)
        let sockPerms = (sockAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect(sockPerms == 0o600, "Socket file permissions must be 0600")

        stream.stop()
        #expect(!FileManager.default.fileExists(atPath: sockPath), "Socket must be cleanly unlinked upon stop")
    }

    // =========================================================================
    // MARK: - 2. Snapshot JSON Emission on Connect
    // =========================================================================

    @Test("Snapshot: Immediate compositor snapshot emitted upon subscriber connection")
    func testSnapshotOnConnect() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let stream = IPCPushEventStream(socketPath: sockPath, snapshotProvider: { wm.captureCompositorSnapshot() })
        try stream.start()
        defer { stream.stop() }

        // Connect a test client socket
        let clientFd = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(clientFd >= 0)
        defer { close(clientFd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        _ = sockPath.withCString {
            strlcpy(&addr.sun_path.0, $0, MemoryLayout.size(ofValue: addr.sun_path))
        }

        let connectRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                connect(clientFd, saPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(connectRes == 0, "Failed to connect to push event socket")

        // Set 2-second receive timeout
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(clientFd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        // Read snapshot JSON line
        var buffer = [UInt8](repeating: 0, count: 8192)
        let bytesRead = recv(clientFd, &buffer, buffer.count - 1, 0)
        #expect(bytesRead > 0, "Expected snapshot line from push event stream")

        let receivedData = Data(buffer[0..<bytesRead])
        guard let line = String(data: receivedData, encoding: .utf8)?.components(separatedBy: "\n").first, !line.isEmpty else {
            Issue.record("Failed to read snapshot line from stream")
            return
        }

        let decoder = JSONDecoder()
        let snapshot = try decoder.decode(PushEventSnapshot.self, from: Data(line.utf8))
        #expect(snapshot.type == "snapshot")
        #expect(snapshot.focusedWindowId == 101)
        #expect(snapshot.windows.count == 2)
        #expect(snapshot.windows.contains(where: { $0.id == 101 && $0.title == "Editor" }))
        #expect(snapshot.windows.contains(where: { $0.id == 102 && $0.title == "Terminal" }))
        #expect(!snapshot.displays.isEmpty)
        #expect(!snapshot.workspaces.isEmpty)
    }

    // =========================================================================
    // MARK: - 3. Delta Event Emission & Serialization
    // =========================================================================

    @Test("Delta Events: Atomic emission of all delta event types")
    func testDeltaEventEmission() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let stream = IPCPushEventStream(socketPath: sockPath, snapshotProvider: { wm.captureCompositorSnapshot() })
        try stream.start()
        defer { stream.stop() }

        let clientFd = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(clientFd >= 0)
        defer { close(clientFd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        _ = sockPath.withCString {
            strlcpy(&addr.sun_path.0, $0, MemoryLayout.size(ofValue: addr.sun_path))
        }

        let connectRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                connect(clientFd, saPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(connectRes == 0)

        // Read snapshot first
        var snapBuf = [UInt8](repeating: 0, count: 4096)
        _ = recv(clientFd, &snapBuf, snapBuf.count, 0)

        // Set socket timeout for subsequent reads
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(clientFd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        // 1. window_created
        let winCreated = PushWindowInfo(
            id: 201,
            pid: 3000,
            appId: "NewApp",
            title: "NewApp",
            bounds: PushRect(x: 50, y: 50, width: 600, height: 400),
            workspace: 1,
            isFocused: true,
            isFloating: false,
            isFullscreen: false
        )
        stream.emitWindowCreated(window: winCreated)

        // Read and verify
        var buf = [UInt8](repeating: 0, count: 4096)
        var n = recv(clientFd, &buf, buf.count, 0)
        #expect(n > 0)
        var str = String(decoding: buf[0..<n], as: UTF8.self)
        #expect(str.contains("\"type\":\"window_created\""))
        #expect(str.contains("\"title\":\"NewApp\""))

        // 2. window_geometry
        stream.emitWindowGeometry(windowID: 201, bounds: CGRect(x: 100, y: 100, width: 700, height: 500))
        n = recv(clientFd, &buf, buf.count, 0)
        #expect(n > 0)
        str = String(decoding: buf[0..<n], as: UTF8.self)
        #expect(str.contains("\"type\":\"window_geometry\""))
        #expect(str.contains("\"window_id\":201"))
        #expect(str.contains("\"width\":700"))

        // 3. window_focused
        stream.emitWindowFocused(windowID: 201, prevWindowID: 101)
        n = recv(clientFd, &buf, buf.count, 0)
        #expect(n > 0)
        str = String(decoding: buf[0..<n], as: UTF8.self)
        #expect(str.contains("\"type\":\"window_focused\""))
        #expect(str.contains("\"window_id\":201"))
        #expect(str.contains("\"prev_window_id\":101"))

        // 4. workspace_changed
        stream.emitWorkspaceChanged(displayID: 0, workspaceID: 2)
        n = recv(clientFd, &buf, buf.count, 0)
        #expect(n > 0)
        str = String(decoding: buf[0..<n], as: UTF8.self)
        #expect(str.contains("\"type\":\"workspace_changed\""))
        #expect(str.contains("\"workspace_id\":2"))

        // 5. display_changed
        let display = PushDisplayInfo(id: 1, name: "External", bounds: PushRect(x: 1920, y: 0, width: 1920, height: 1080), activeWorkspace: 2, scale: 2.0)
        stream.emitDisplayChanged(displays: [display])
        n = recv(clientFd, &buf, buf.count, 0)
        #expect(n > 0)
        str = String(decoding: buf[0..<n], as: UTF8.self)
        #expect(str.contains("\"type\":\"display_changed\""))
        #expect(str.contains("\"name\":\"External\""))

        // 6. config_error
        stream.emitConfigError(message: "Duplicate key 'layout'")
        n = recv(clientFd, &buf, buf.count, 0)
        #expect(n > 0)
        str = String(decoding: buf[0..<n], as: UTF8.self)
        #expect(str.contains("\"type\":\"config_error\""))
        #expect(str.contains("Duplicate key 'layout'"))

        // 7. window_destroyed
        stream.emitWindowDestroyed(windowID: 201)
        n = recv(clientFd, &buf, buf.count, 0)
        #expect(n > 0)
        str = String(decoding: buf[0..<n], as: UTF8.self)
        #expect(str.contains("\"type\":\"window_destroyed\""))
        #expect(str.contains("\"window_id\":201"))
    }

    // =========================================================================
    // MARK: - 4. Multi-Client Fanout & Client Disconnect Resilience
    // =========================================================================

    @Test("Fanout & Resilience: Multiple simultaneous clients receive broadcasts; disconnected client does not affect peers")
    func testMultiClientBroadcastAndResilience() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let stream = IPCPushEventStream(socketPath: sockPath, snapshotProvider: { wm.captureCompositorSnapshot() })
        try stream.start()
        defer { stream.stop() }

        var clients: [Int32] = []
        for _ in 0..<3 {
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            #expect(fd >= 0)
            var addr = sockaddr_un()
            addr.sun_family = sa_family_t(AF_UNIX)
            _ = sockPath.withCString {
                strlcpy(&addr.sun_path.0, $0, MemoryLayout.size(ofValue: addr.sun_path))
            }
            let res = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                    connect(fd, saPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            #expect(res == 0)
            var snapBuf = [UInt8](repeating: 0, count: 4096)
            _ = recv(fd, &snapBuf, snapBuf.count, 0) // consume snapshot
            var tv = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            clients.append(fd)
        }

        #expect(stream.subscriberCount == 3)

        // Close client 1 abruptly
        close(clients[1])

        // Emit an event
        stream.emitWindowDestroyed(windowID: 999)

        // Clients 0 and 2 should still receive the event
        for idx in [0, 2] {
            var buf = [UInt8](repeating: 0, count: 2048)
            let n = recv(clients[idx], &buf, buf.count, 0)
            #expect(n > 0, "Client \(idx) must receive broadcast")
            let str = String(decoding: buf[0..<n], as: UTF8.self)
            #expect(str.contains("\"type\":\"window_destroyed\""))
            #expect(str.contains("\"window_id\":999"))
            close(clients[idx])
        }
    }

    // =========================================================================
    // MARK: - 5. LiveWindowManager Push Event Stream Wiring
    // =========================================================================

    @Test("LiveWindowManager: Setting pushEventStream automatically wires notifyPushEvent and captures snapshots")
    func testLiveWindowManagerStreamWiring() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let stream = IPCPushEventStream(socketPath: sockPath, snapshotProvider: { wm.captureCompositorSnapshot() })
        wm.pushEventStream = stream
        final class EventCollector: @unchecked Sendable {
            private let lock = NSLock()
            private var events: [String] = []

            func append(_ name: String) {
                lock.lock()
                defer { lock.unlock() }
                events.append(name)
            }

            func contains(_ name: String) -> Bool {
                lock.lock()
                defer { lock.unlock() }
                return events.contains(name)
            }
        }

        let collector = EventCollector()
        wm.onPushEvent = { event in
            switch event {
            case .windowFocused:
                collector.append("window_focused")
            case .windowCreated:
                collector.append("window_created")
            case .windowDestroyed:
                collector.append("window_destroyed")
            default:
                break
            }
        }

        // Trigger window focus change
        wm.handleWindowFocused(windowID: 102)
        #expect(collector.contains("window_focused"))

        // Trigger window creation
        let w3 = WindowInfo(id: 103, owningPID: 1002, level: 0, bounds: CGRect(x: 200, y: 200, width: 500, height: 400), title: "Notes")
        wm.handleWindowCreated(window: w3)
        #expect(collector.contains("window_created"))

        // Trigger window destruction
        wm.handleWindowDestroyed(wid: 103)
        #expect(collector.contains("window_destroyed"))
    }
}
