import Foundation
import CoreGraphics
#if canImport(Darwin)
import Darwin
#endif

// MARK: - Snapshot & Delta Event Models

public struct PushRect: Sendable, Codable, Equatable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(cgRect: CGRect) {
        self.x = Double(cgRect.origin.x)
        self.y = Double(cgRect.origin.y)
        self.width = Double(cgRect.size.width)
        self.height = Double(cgRect.size.height)
    }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

public struct PushDisplayInfo: Sendable, Codable, Equatable {
    public let id: UInt32
    public let name: String
    public let bounds: PushRect
    public let activeWorkspace: UInt64
    public let scale: Double

    public init(id: UInt32, name: String, bounds: PushRect, activeWorkspace: UInt64, scale: Double) {
        self.id = id
        self.name = name
        self.bounds = bounds
        self.activeWorkspace = activeWorkspace
        self.scale = scale
    }
}

public struct PushWorkspaceInfo: Sendable, Codable, Equatable {
    public let id: UInt64
    public let displayId: UInt32
    public let isSpecial: Bool
    public let layout: String
    public let windows: [UInt32]

    public init(id: UInt64, displayId: UInt32, isSpecial: Bool, layout: String, windows: [UInt32]) {
        self.id = id
        self.displayId = displayId
        self.isSpecial = isSpecial
        self.layout = layout
        self.windows = windows
    }
}

public struct PushWindowInfo: Sendable, Codable, Equatable {
    public let id: UInt32
    public let pid: pid_t
    public let appId: String?
    public let title: String?
    public let bounds: PushRect
    public let workspace: UInt64
    public let isFocused: Bool
    public let isFloating: Bool
    public let isFullscreen: Bool

    public init(
        id: UInt32,
        pid: pid_t,
        appId: String?,
        title: String?,
        bounds: PushRect,
        workspace: UInt64,
        isFocused: Bool,
        isFloating: Bool,
        isFullscreen: Bool
    ) {
        self.id = id
        self.pid = pid
        self.appId = appId
        self.title = title
        self.bounds = bounds
        self.workspace = workspace
        self.isFocused = isFocused
        self.isFloating = isFloating
        self.isFullscreen = isFullscreen
    }
}

public struct PushEventSnapshot: Sendable, Codable, Equatable {
    public let type: String
    public let timestamp: Double
    public let displays: [PushDisplayInfo]
    public let workspaces: [PushWorkspaceInfo]
    public let windows: [PushWindowInfo]
    public let focusedWindowId: UInt32?

    public init(
        displays: [PushDisplayInfo],
        workspaces: [PushWorkspaceInfo],
        windows: [PushWindowInfo],
        focusedWindowId: UInt32?,
        timestamp: Double = Date().timeIntervalSince1970
    ) {
        self.type = "snapshot"
        self.timestamp = timestamp
        self.displays = displays
        self.workspaces = workspaces
        self.windows = windows
        self.focusedWindowId = focusedWindowId
    }
}

public struct PushWindowCreatedEvent: Sendable, Codable, Equatable {
    public let type: String
    public let timestamp: Double
    public let window: PushWindowInfo

    public init(window: PushWindowInfo, timestamp: Double = Date().timeIntervalSince1970) {
        self.type = "window_created"
        self.timestamp = timestamp
        self.window = window
    }
}

public struct PushWindowDestroyedEvent: Sendable, Codable, Equatable {
    public let type: String
    public let timestamp: Double
    public let window_id: UInt32

    public init(windowID: UInt32, timestamp: Double = Date().timeIntervalSince1970) {
        self.type = "window_destroyed"
        self.timestamp = timestamp
        self.window_id = windowID
    }
}

public struct PushWindowFocusedEvent: Sendable, Codable, Equatable {
    public let type: String
    public let timestamp: Double
    public let window_id: UInt32
    public let prev_window_id: UInt32?

    public init(windowID: UInt32, prevWindowID: UInt32?, timestamp: Double = Date().timeIntervalSince1970) {
        self.type = "window_focused"
        self.timestamp = timestamp
        self.window_id = windowID
        self.prev_window_id = prevWindowID
    }
}

public struct PushWindowGeometryEvent: Sendable, Codable, Equatable {
    public let type: String
    public let timestamp: Double
    public let window_id: UInt32
    public let bounds: PushRect
    public let is_animating: Bool

    public init(windowID: UInt32, bounds: PushRect, isAnimating: Bool, timestamp: Double = Date().timeIntervalSince1970) {
        self.type = "window_geometry"
        self.timestamp = timestamp
        self.window_id = windowID
        self.bounds = bounds
        self.is_animating = isAnimating
    }
}

public struct PushWorkspaceChangedEvent: Sendable, Codable, Equatable {
    public let type: String
    public let timestamp: Double
    public let display_id: UInt32
    public let workspace_id: UInt64

    public init(displayID: UInt32, workspaceID: UInt64, timestamp: Double = Date().timeIntervalSince1970) {
        self.type = "workspace_changed"
        self.timestamp = timestamp
        self.display_id = displayID
        self.workspace_id = workspaceID
    }
}

public struct PushDisplayChangedEvent: Sendable, Codable, Equatable {
    public let type: String
    public let timestamp: Double
    public let displays: [PushDisplayInfo]

    public init(displays: [PushDisplayInfo], timestamp: Double = Date().timeIntervalSince1970) {
        self.type = "display_changed"
        self.timestamp = timestamp
        self.displays = displays
    }
}

public struct PushConfigErrorEvent: Sendable, Codable, Equatable {
    public let type: String
    public let timestamp: Double
    public let message: String

    public init(message: String, timestamp: Double = Date().timeIntervalSince1970) {
        self.type = "config_error"
        self.timestamp = timestamp
        self.message = message
    }
}

public enum PushEvent: Sendable {
    case snapshot(PushEventSnapshot)
    case windowCreated(PushWindowInfo)
    case windowDestroyed(windowID: UInt32)
    case windowFocused(windowID: UInt32, prevWindowID: UInt32?)
    case windowGeometry(windowID: UInt32, bounds: CGRect, isAnimating: Bool)
    case workspaceChanged(displayID: UInt32, workspaceID: UInt64)
    case displayChanged(displays: [PushDisplayInfo])
    case configError(message: String)
}

// MARK: - IPCPushEventStream Manager

/// High-throughput, asynchronous push event stream over UNIX domain socket
/// (`~/.config/omniblack/omniblack-events.sock`). Emits a full compositor snapshot
/// upon subscriber connection followed by atomic newline-delimited JSON delta events.
public final class IPCPushEventStream: @unchecked Sendable {
    public let socketPath: String
    public var snapshotProvider: (@Sendable () -> PushEventSnapshot?)?

    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var acceptSource: (any DispatchSourceRead)?
    private var subscribers: Set<Int32> = []
    private var isRunning: Bool = false
    private let queue = DispatchQueue(label: "com.omniblack.ipc.pushstream", qos: .userInteractive)
    private let encoder: JSONEncoder

    public static var defaultSocketPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/omniblack/omniblack-events.sock").path
    }

    public init(
        socketPath: String = defaultSocketPath,
        snapshotProvider: (@Sendable () -> PushEventSnapshot?)? = nil
    ) {
        self.socketPath = socketPath
        self.snapshotProvider = snapshotProvider
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        self.encoder = enc
    }

    deinit {
        stop()
    }

    /// Starts listening on the UNIX domain socket for subscriber connections.
    @discardableResult
    public func start() throws -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard !isRunning else { return true }

        // 1. Ensure directory exists with 0700 permissions
        let dir = URL(fileURLWithPath: socketPath).deletingLastPathComponent().path
        if !FileManager.default.fileExists(atPath: dir) {
            try FileManager.default.createDirectory(
                atPath: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } else {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir)
        }

        // 2. Remove stale socket
        if FileManager.default.fileExists(atPath: socketPath) {
            unlink(socketPath)
        }

        // 3. Create non-blocking socket
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        var nosigpipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = socketPath.utf8CString
        guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            close(fd)
            throw POSIXError(.ENAMETOOLONG)
        }

        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBytes { src in
                raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard bindResult == 0 else {
            let err = errno
            close(fd)
            throw POSIXError(POSIXErrorCode(rawValue: err) ?? .EADDRINUSE)
        }

        guard listen(fd, 32) == 0 else {
            let err = errno
            close(fd)
            throw POSIXError(POSIXErrorCode(rawValue: err) ?? .EIO)
        }

        // Secure file permissions (0600)
        chmod(socketPath, 0o600)

        // 4. Accept connections via DispatchSourceRead
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.acceptConnections()
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()

        self.listenFD = fd
        self.acceptSource = source
        self.isRunning = true
        return true
    }

    /// Stops the socket server and disconnects all active subscribers.
    public func stop() {
        lock.lock()
        defer { lock.unlock() }

        guard isRunning else { return }
        isRunning = false

        acceptSource?.cancel()
        acceptSource = nil
        listenFD = -1

        for clientFD in subscribers {
            close(clientFD)
        }
        subscribers.removeAll()

        unlink(socketPath)
    }

    public var subscriberCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return subscribers.count
    }

    // MARK: - Connection Intake & Snapshot Delivery

    private func acceptConnections() {
        while true {
            var clientAddr = sockaddr_un()
            var clientLen = socklen_t(MemoryLayout<sockaddr_un>.size)

            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    accept(listenFD, sa, &clientLen)
                }
            }

            guard clientFD >= 0 else {
                let err = errno
                if err == EAGAIN || err == EWOULDBLOCK || err == EINTR {
                    break
                }
                break
            }

            var nosigpipe: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

            let flags = fcntl(clientFD, F_GETFL, 0)
            _ = fcntl(clientFD, F_SETFL, flags | O_NONBLOCK)

            // Register subscriber
            lock.lock()
            subscribers.insert(clientFD)
            let provider = self.snapshotProvider
            lock.unlock()

            // Emit snapshot on connect
            let snapshot = provider?() ?? PushEventSnapshot(
                displays: [],
                workspaces: [],
                windows: [],
                focusedWindowId: nil
            )
            sendPayload(snapshot, to: clientFD)
        }
    }

    // MARK: - Event Broadcast & Emitters

    public func emitSnapshot(_ snapshot: PushEventSnapshot? = nil) {
        let snap = snapshot ?? snapshotProvider?() ?? PushEventSnapshot(
            displays: [],
            workspaces: [],
            windows: [],
            focusedWindowId: nil
        )
        broadcastPayload(snap)
    }

    public func emitWindowCreated(window: PushWindowInfo) {
        let ev = PushWindowCreatedEvent(window: window)
        broadcastPayload(ev)
    }

    public func emitWindowDestroyed(windowID: UInt32) {
        let ev = PushWindowDestroyedEvent(windowID: windowID)
        broadcastPayload(ev)
    }

    public func emitWindowFocused(windowID: UInt32, prevWindowID: UInt32? = nil) {
        let ev = PushWindowFocusedEvent(windowID: windowID, prevWindowID: prevWindowID)
        broadcastPayload(ev)
    }

    public func emitWindowGeometry(windowID: UInt32, bounds: CGRect, isAnimating: Bool = false) {
        let ev = PushWindowGeometryEvent(windowID: windowID, bounds: PushRect(cgRect: bounds), isAnimating: isAnimating)
        broadcastPayload(ev)
    }

    public func emitWorkspaceChanged(displayID: UInt32, workspaceID: UInt64) {
        let ev = PushWorkspaceChangedEvent(displayID: displayID, workspaceID: workspaceID)
        broadcastPayload(ev)
    }

    public func emitDisplayChanged(displays: [PushDisplayInfo]) {
        let ev = PushDisplayChangedEvent(displays: displays)
        broadcastPayload(ev)
    }

    public func emitConfigError(message: String) {
        let ev = PushConfigErrorEvent(message: message)
        broadcastPayload(ev)
    }

    public func broadcast(_ event: PushEvent) {
        switch event {
        case .snapshot(let s):
            emitSnapshot(s)
        case .windowCreated(let w):
            emitWindowCreated(window: w)
        case .windowDestroyed(let wid):
            emitWindowDestroyed(windowID: wid)
        case .windowFocused(let wid, let prev):
            emitWindowFocused(windowID: wid, prevWindowID: prev)
        case .windowGeometry(let wid, let bounds, let anim):
            emitWindowGeometry(windowID: wid, bounds: bounds, isAnimating: anim)
        case .workspaceChanged(let did, let ws):
            emitWorkspaceChanged(displayID: did, workspaceID: ws)
        case .displayChanged(let displays):
            emitDisplayChanged(displays: displays)
        case .configError(let msg):
            emitConfigError(message: msg)
        }
    }

    // MARK: - Low-Level Non-Blocking Wire Output

    private func broadcastPayload<T: Encodable>(_ item: T) {
        guard let data = serialize(item) else { return }

        lock.lock()
        let clients = Array(subscribers)
        lock.unlock()

        guard !clients.isEmpty else { return }

        var staleClients: [Int32] = []
        for clientFD in clients {
            if !writeNonBlocking(data: data, to: clientFD) {
                staleClients.append(clientFD)
            }
        }

        if !staleClients.isEmpty {
            lock.lock()
            for fd in staleClients {
                subscribers.remove(fd)
                close(fd)
            }
            lock.unlock()
        }
    }

    private func sendPayload<T: Encodable>(_ item: T, to clientFD: Int32) {
        guard let data = serialize(item) else { return }
        if !writeNonBlocking(data: data, to: clientFD) {
            lock.lock()
            subscribers.remove(clientFD)
            close(clientFD)
            lock.unlock()
        }
    }

    private func serialize<T: Encodable>(_ item: T) -> Data? {
        guard var encoded = try? encoder.encode(item) else { return nil }
        encoded.append(0x0A) // Newline '\n'
        return encoded
    }

    private func writeNonBlocking(data: Data, to fd: Int32) -> Bool {
        return data.withUnsafeBytes { rawPtr in
            guard let base = rawPtr.baseAddress else { return true }
            var written = 0
            let total = data.count

            while written < total {
                let n = write(fd, base + written, total - written)
                if n > 0 {
                    written += n
                } else if n < 0 {
                    let err = errno
                    if err == EINTR {
                        continue
                    }
                    if err == EAGAIN || err == EWOULDBLOCK {
                        // In high-throughput streaming, slow client buffer full -> drop client
                        return false
                    }
                    if err == EPIPE || err == ECONNRESET {
                        return false
                    }
                    return false
                } else {
                    return false
                }
            }
            return true
        }
    }
}

// MARK: - Streaming Client Interface

public enum IPCPushEventClient {
    /// Connects to the push event stream socket and streams events line-by-line.
    ///
    /// - Parameters:
    ///   - socketPath: Path to the unix domain socket.
    ///   - onEvent: Closure invoked for every received line. Return false to stop streaming.
    public static func listen(
        socketPath: String = IPCPushEventStream.defaultSocketPath,
        onEvent: @escaping @Sendable (String) -> Bool
    ) throws {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { close(fd) }

        var nosigpipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)

        let pathBytes = socketPath.utf8CString
        guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            throw POSIXError(.ENAMETOOLONG)
        }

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
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard connectResult == 0 else {
            let err = errno
            throw POSIXError(POSIXErrorCode(rawValue: err) ?? .ECONNREFUSED)
        }

        var buffer = [UInt8](repeating: 0, count: 65536)
        var lineBuffer = Data()

        while true {
            let bytesRead = read(fd, &buffer, buffer.count)
            if bytesRead > 0 {
                lineBuffer.append(buffer, count: bytesRead)

                while let newlineIndex = lineBuffer.firstIndex(of: 0x0A) {
                    let lineData = lineBuffer.subdata(in: 0..<newlineIndex)
                    lineBuffer.removeSubrange(0...newlineIndex)

                    if let lineString = String(data: lineData, encoding: .utf8) {
                        let shouldContinue = onEvent(lineString)
                        if !shouldContinue {
                            return
                        }
                    }
                }
            } else if bytesRead == 0 {
                // EOF / connection closed by server
                break
            } else {
                let err = errno
                if err == EINTR { continue }
                throw POSIXError(POSIXErrorCode(rawValue: err) ?? .EIO)
            }
        }
    }
}
