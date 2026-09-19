# Milestone M6 Exploration Report: UNIX Domain Socket Server Architecture & JSON-RPC 2.0 Protocol

**Agent**: `teamwork_preview_explorer_m6_gen4_1`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_1`  
**Target Recipient**: `parent` (`6616cef2-7460-4c15-b7ab-c3558ea04b5d`)  
**Artifacts Produced**:
- `handoff.md`: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_1/handoff.md`
- `BRIEFING.md`: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_1/BRIEFING.md`
- `progress.md`: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_1/progress.md`

---

## 1. Observation

Direct source inspection and tool execution across the codebase revealed the following exact facts:

### 1.1 Existing IPC Files in the Codebase
- `Sources/OmniCore/IPCSocketServer.swift` (533 lines): Houses the current `IPCSocketServer` (lines 103–466), `IPCRequest` (lines 6–29), `SystemStateResponse` (lines 71–97), and `IPCSocketClient` (lines 471–532). Note: `PROJECT.md:50` referenced `Sources/OmniCore/IPC/OmniControlSocket.swift`, but the actual implementation resides directly at `Sources/OmniCore/IPCSocketServer.swift`.
- `Sources/omniblackd/main.swift` (lines 170–199 & 722–751):
  - CLI `msg` subcommand interception at lines 170–199: parses arguments, invokes `IPCSocketClient.send(command: commandStr)`, prints response to stdout, and exits with 0 or 1.
  - Socket server initialization at lines 722–751: creates `IPCSocketServer(windowManager: windowManager)`, binds subsystem callbacks (`onOverviewToggle`, `onConfigReload`, `onBorderUpdate`, `currentConfigProvider`), and starts listening on `~/.config/omniblack/omniblack.sock`.
  - Clean signal shutdown at lines 781–802 (`shutdownDaemon` on SIGINT/SIGTERM) invokes `ipcSocketServer?.stop()`.
- `Tests/OmniCoreTests/IPCSocketTests.swift` (91 lines): Contains 2 integration tests (`testSocketServerCommandProcessing` and `testSocketServerEndToEndCommunication`).
  - Executing `swift test --filter IPCSocketTests` completed in 0.034s with 2/2 passing tests.

### 1.2 Socket Lifecycle & Permissions Gaps
In `Sources/OmniCore/IPCSocketServer.swift:145–198`:
1. **Directory Permissions**:
   ```swift
   let dir = URL(fileURLWithPath: socketPath).deletingLastPathComponent().path
   if !FileManager.default.fileExists(atPath: dir) {
       try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
   }
   ```
   *Issue*: Directory creation lacks POSIX attribute enforcement (`0700`). In multi-user macOS environments, this leaves the directory subject to standard umask permissions.
2. **Socket File Permissions**:
   *Issue*: `chmod(socketPath, 0600)` is completely absent after `bind()`. Any local user process on the machine could potentially connect to the socket depending on umask.
3. **SO_NOSIGPIPE Omission**:
   *Issue*: `setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, ...)` is NOT called on `serverFD` or accepted `clientFD`. At line 280, `write(fd, responseData, responseData.utf8.count)` performs an unshielded write. If a client abruptly closes the socket, the kernel sends `SIGPIPE`, which immediately kills `omniblackd` because `SIGPIPE` is not ignored.
4. **Blind Stale Socket Unlinking**:
   Line 152: `unlink(socketPath)` is executed unconditionally. If another active `omniblackd` daemon is running, this blindly unlinks the active daemon's socket file without detecting the conflict.

### 1.3 Concurrency & I/O Loop Bottlenecks
In `Sources/OmniCore/IPCSocketServer.swift:108, 204–214, 237–281`:
1. **Serial Queue Bottleneck**:
   `private let queue = DispatchQueue(label: "com.omniblack.ipcserver", qos: .userInteractive)`
   The server uses a single serial queue.
2. **Blocking Client Socket**:
   In `acceptConnections()`:
   ```swift
   let clientFD = accept(serverFD, sa, &clientLen)
   ...
   queue.async { [weak self] in
       self?.handleClient(fd: clientFD)
   }
   ```
   On Darwin, `accept()` does NOT inherit `O_NONBLOCK` from `serverFD`. Thus, `clientFD` is a blocking descriptor. In `handleClient(fd:)`, `let bytesRead = read(fd, &buffer, buffer.count - 1)` performs a blocking read on the serial queue with NO receive timeout (`SO_RCVTIMEO`).
   *Consequence*: If any client connects and delays or stalls before sending data, it blocks the GCD serial thread, freezing all subsequent client connections and requests.
3. **Fixed Buffer & Partial Framing**:
   `var buffer = [UInt8](repeating: 0, count: 8192)` reads only once without stream framing. Requests exceeding 8KB or split across TCP/UNIX packet boundaries are truncated.

### 1.4 Protocol Gap: Ad-Hoc JSON vs. JSON-RPC 2.0
In `Sources/OmniCore/IPCSocketServer.swift:6–29, 330–412`:
1. **Non-Compliant Request Schema**:
   `IPCRequest` expects `command: String` and flat fields (`direction`, `targetID`, `index`, `width`, `color`). It does not recognize `"jsonrpc": "2.0"`, `"method": "..."`, or `"params": { ... }`.
   Sending standard JSON-RPC 2.0 (`{"jsonrpc":"2.0","id":1,"method":"focus","params":{"direction":"left"}}`) fails with `"Invalid JSON format"`.
2. **Non-Compliant Response Schema**:
   Responses are ad-hoc JSON:
   - Success: `{"status":"ok","focusedWindowID":101}` or `{"status":"ok","action":"swap_right"}`
   - Error: `{"status":"error","error":"Unknown command: 'xyz'"}`
   JSON-RPC 2.0 requires:
   - Success: `{"jsonrpc":"2.0","id":<id>,"result":{...}}`
   - Error: `{"jsonrpc":"2.0","id":<id>,"error":{"code":<code>,"message":"<msg>"}}`

---

## 2. Logic Chain

1. **Premise 1**: Security on a multi-user UNIX/macOS system requires strict permissions for IPC control interfaces.
   - *Reasoning*: Because `omniblackd` controls window placement, focus, and system state, allowing arbitrary local users to write to `omniblack.sock` would allow local privilege escalation or window hijacking.
   - *Deduction*: Directory `~/.config/omniblack` must be created with mode `0700` (`rwx------`), and the socket file itself must be explicitly restricted via `chmod(socketPath, 0o600)` (`rw-------`).

2. **Premise 2**: Daemon resilience requires fault-tolerant socket initialization and teardown.
   - *Reasoning*: Unconditional `unlink(socketPath)` before checking socket activity can corrupt a currently running daemon's IPC endpoint. Conversely, failing to unlink a dead socket prevents restart after a crash (`EADDRINUSE`).
   - *Deduction*: The daemon should perform a non-blocking probe `connect()` to `socketPath`. If `connect()` succeeds, another daemon is running, so startup must abort with `EADDRINUSE`. If `connect()` fails with `ECONNREFUSED` or `ENOENT`, the socket is stale and can safely be unlinked.

3. **Premise 3**: Darwin kernel signal mechanics will terminate any process that writes to a disconnected socket unless explicitly shielded.
   - *Reasoning*: If a CLI client (`omniblackd msg`) exits or times out while the server is formulating a response, `write(clientFD)` emits `SIGPIPE`. Without `SO_NOSIGPIPE`, this kills `omniblackd`.
   - *Deduction*: Both `serverFD` and every accepted `clientFD` must set `SO_NOSIGPIPE` via `setsockopt`.

4. **Premise 4**: Swift 6 strict concurrency and high-throughput responsiveness require non-blocking I/O and concurrent request servicing.
   - *Reasoning*: Serializing client execution and issuing blocking `read()` calls without timeouts on a single serial GCD queue creates a denial-of-service vector where a single stalled client hangs the server.
   - *Deduction*: `clientFD` must be configured with `SO_RCVTIMEO` and `SO_SNDTIMEO` (e.g. 1.0s), and client handling must be dispatched concurrently (e.g. `DispatchQueue.global(qos: .userInteractive)` or detached `Task`), leaving the GCD accept loop unblocked. Furthermore, window manager manipulations are already protected by `LiveWindowManager`'s `NSRecursiveLock`, and UI updates are safely hopped to `@MainActor`.

5. **Premise 5**: Specification compliance with JSON-RPC 2.0 must preserve backward compatibility with existing CLI usage and unit tests.
   - *Reasoning*: `ORIGINAL_REQUEST.md` (R6) specifies JSON-RPC protocol support, while existing tests and scripts use shorthand strings like `focus left` or check for `"status":"ok"`.
   - *Deduction*: The parser can decode both native JSON-RPC 2.0 requests (`method`, `params`, `id`) and compact CLI tokens (`focus left`). By embedding `"status": "ok"` inside the JSON-RPC `"result"` dictionary (and `"status": "error"` alongside JSON-RPC `"error"`), the server becomes 100% compliant with JSON-RPC 2.0 while maintaining 100% test compatibility.

---

## 3. Concrete Architectural Recommendations & Schemas

### 3.1 JSON-RPC 2.0 Schema & Data Model

```swift
// MARK: - JSON-RPC 2.0 Protocol Types

public enum JSONRPCID: Sendable, Codable, Equatable, Hashable, CustomStringConvertible {
    case int(Int)
    case string(String)
    case null

    public var description: String {
        switch self {
        case .int(let v): return "\(v)"
        case .string(let s): return "\"\(s)\""
        case .null: return "null"
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let i = try? container.decode(Int.self) {
            self = .int(i)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .int(let v): try container.encode(v)
        case .string(let s): try container.encode(s)
        case .null: try container.encodeNil()
        }
    }
}

public struct JSONRPCErrorPayload: Sendable, Codable, Equatable {
    public var code: Int
    public var message: String
    public var data: String?

    public init(code: Int, message: String, data: String? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }

    // Standard JSON-RPC 2.0 codes
    public static let parseError     = JSONRPCErrorPayload(code: -32700, message: "Parse error")
    public static let invalidRequest = JSONRPCErrorPayload(code: -32600, message: "Invalid Request")
    public static let methodNotFound = JSONRPCErrorPayload(code: -32601, message: "Method not found")
    public static let invalidParams  = JSONRPCErrorPayload(code: -32602, message: "Invalid params")
    public static let internalError  = JSONRPCErrorPayload(code: -32603, message: "Internal error")

    // OmniBlack custom codes (-32000 to -32099)
    public static func windowNotFound(wid: UInt32) -> JSONRPCErrorPayload {
        JSONRPCErrorPayload(code: -32001, message: "Window \(wid) not found")
    }
    public static let noFocusedWindow = JSONRPCErrorPayload(code: -32002, message: "No focused window")
    public static func actionNoOp(message: String) -> JSONRPCErrorPayload {
        JSONRPCErrorPayload(code: -32003, message: message)
    }
    public static func subsystemUnavailable(name: String) -> JSONRPCErrorPayload {
        JSONRPCErrorPayload(code: -32004, message: "Subsystem unavailable: \(name)")
    }
}

public struct JSONRPCRequestPayload: Sendable, Codable {
    public var jsonrpc: String = "2.0"
    public var id: JSONRPCID?
    public var method: String
    public var params: [String: AnyCodableValue]?
}

public struct JSONRPCSuccessResponse<T: Sendable & Codable>: Sendable, Codable {
    public var jsonrpc: String = "2.0"
    public var id: JSONRPCID
    public var result: T
}

public struct JSONRPCErrorResponse: Sendable, Codable {
    public var jsonrpc: String = "2.0"
    public var id: JSONRPCID
    public var error: JSONRPCErrorPayload
    public var status: String = "error" // Backward compatibility
}
```

### 3.2 Complete IPC Method Catalog (13 Operations)

| # | JSON-RPC Method | CLI Shorthand | Parameters | Example Request | Success Result |
|---|---|---|---|---|---|
| 1 | `ping` | `ping` | None | `{"jsonrpc":"2.0","id":1,"method":"ping"}` | `{"status":"ok","message":"pong"}` |
| 2 | `focus` | `focus <dir\|id>` | `direction`: "left"/"right"/"up"/"down" or `windowID`: Int | `{"direction":"left"}` | `{"status":"ok","focusedWindowID":101}` |
| 3 | `swap` | `swap <dir>` | `direction`: "left"/"right"/"up"/"down" | `{"direction":"right"}` | `{"status":"ok","action":"swap_right"}` |
| 4 | `move` | `move <dir>` | `direction`: "left"/"right"/"up"/"down" | `{"direction":"up"}` | `{"status":"ok","action":"move_up"}` |
| 5 | `group_tab` | `group-tab [dir]` | `direction`: String (default "right") | `{"direction":"right"}` | `{"status":"ok","action":"group_tab"}` |
| 6 | `ungroup_tab` | `ungroup-tab [id]` | `windowID`: UInt32 (optional) | `{"windowID":101}` | `{"status":"ok","action":"ungroup_tab"}` |
| 7 | `cycle_tab` | `cycle-tab [next\|prev]` | `direction`: "next"/"prev" or `forward`: Bool | `{"direction":"next"}` | `{"status":"ok","activeWindowID":102}` |
| 8 | `select_tab` | `select-tab <idx>` | `index`: Int (0-indexed) | `{"index":2}` | `{"status":"ok","activeWindowID":103}` |
| 9 | `toggle_fullscreen` | `toggle-fullscreen [id]` | `windowID`: UInt32 (optional) | `{}` | `{"status":"ok","isFullscreen":true}` |
| 10 | `toggle_floating` | `toggle-floating [id]` | `windowID`: UInt32 (optional) | `{}` | `{"status":"ok","isFloating":true}` |
| 11 | `toggle_overview` | `toggle-overview` | None | `{}` | `{"status":"ok","action":"toggle_overview"}` |
| 12 | `get_state` | `get-state` | None | `{}` | `SystemStateResponse` |
| 13 | `set_border` | `set-border [w] [c]` | `width`: Double, `color`: String, `radius`: Double, `enabled`: Bool | `{"width":3.0,"color":"#00ffff"}` | `{"status":"ok","action":"set_border"}` |
| 14 | `reload_config` | `reload-config` | None | `{}` | `{"status":"ok","action":"reload_config"}` |

### 3.3 Enhanced Socket Lifecycle Implementation Pattern

```swift
public func start() throws -> Bool {
    lock.lock()
    defer { lock.unlock() }

    guard !isRunning else { return true }

    // 1. Ensure parent directory exists with 0700 permissions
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

    // 2. Stale socket detection via non-blocking probe connect
    if FileManager.default.fileExists(atPath: socketPath) {
        let probeFD = socket(AF_UNIX, SOCK_STREAM, 0)
        if probeFD >= 0 {
            var addr = sockaddr_un()
            addr.sun_family = sa_family_t(AF_UNIX)
            let pathBytes = socketPath.utf8CString
            withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
                let raw = UnsafeMutableRawPointer(ptr)
                pathBytes.withUnsafeBytes { src in
                    raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
                }
            }
            #if canImport(Darwin)
            addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
            #endif

            let probeResult = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    connect(probeFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            close(probeFD)

            if probeResult == 0 {
                // Active daemon is running
                throw POSIXError(.EADDRINUSE)
            } else {
                // Daemon crashed or socket is stale
                unlink(socketPath)
            }
        } else {
            unlink(socketPath)
        }
    }

    // 3. Socket creation
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

    // Non-blocking server FD
    let flags = fcntl(fd, F_GETFL, 0)
    _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

    // SO_NOSIGPIPE
    var nosigpipe: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

    // 4. Bind & set 0600 permissions
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let pathBytes = socketPath.utf8CString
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

    // Restrict socket file to 0600 (owner read+write only)
    chmod(socketPath, 0o600)

    guard listen(fd, 64) == 0 else {
        let err = errno
        close(fd)
        throw POSIXError(POSIXErrorCode(rawValue: err) ?? .EIO)
    }

    self.serverFD = fd
    self.isRunning = true

    // 5. DispatchSourceRead for asynchronous connection intake
    let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
    source.setEventHandler { [weak self] in
        self?.acceptConnections()
    }
    source.setCancelHandler {
        close(fd)
    }
    self.acceptSource = source
    source.resume()
    return true
}
```

### 3.4 Concurrency & Client I/O Pattern

```swift
private func acceptConnections() {
    while true {
        var clientAddr = sockaddr_un()
        var clientLen = socklen_t(MemoryLayout<sockaddr_un>.size)

        let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                accept(serverFD, sa, &clientLen)
            }
        }

        if clientFD < 0 {
            let err = errno
            if err == EWOULDBLOCK || err == EAGAIN {
                break
            }
            break
        }

        // Configure client socket
        var nosigpipe: Int32 = 1
        setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

        var tv = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        // Dispatch client processing concurrently to avoid blocking other clients
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            self?.handleClient(fd: clientFD)
        }
    }
}
```

---

## 4. Caveats

1. **`sockaddr_un` Path Length Limit**:
   Darwin restricts `sun_path` to 104 bytes (including null terminator). For standard paths like `/Users/<username>/.config/omniblack/omniblack.sock`, path lengths are ~45 bytes. For extremely deep custom paths, checking `pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path)` will correctly throw `.ENAMETOOLONG`.
2. **Main Thread Safety for UI Operations**:
   `LiveWindowManager` internal operations (`handleSwap`, `handleDirectionalMove`) are thread-safe and protected by `NSRecursiveLock`. However, border manipulation (`borderManager`) and status bar refreshes are `@MainActor`-bound. When `set_border` or `focus` updates borders, it must continue using `Task { @MainActor in ... }` to avoid main thread concurrency violations.
3. **No Breakage of Legacy Tests**:
   Any enhancement to `IPCSocketServer` must maintain the exact keys expected by `IPCSocketTests.swift` (`"status":"ok"`, `"message":"pong"`, `"windows"`, `"isFullscreen":true`, `"status":"error"`). Embedding those keys inside the JSON-RPC response guarantees seamless backward compatibility.

---

## 5. Conclusion

1. **Architecture Status**: The existing `Sources/OmniCore/IPCSocketServer.swift` provides a functional baseline for IPC, but contains critical gaps in JSON-RPC 2.0 protocol compliance, socket security permissions (`0600`/`0700`), `SO_NOSIGPIPE` signal safety, stale socket conflict detection, and concurrent connection scaling.
2. **Actionable Roadmap for Worker**:
   - Add `JSONRPC.swift` (or extend `IPCSocketServer.swift`) with `JSONRPCID`, `JSONRPCErrorPayload`, and `AnyCodableParameter`.
   - Update `IPCSocketServer.start()` to enforce directory permissions `0700`, probe for active daemons before unlinking, set `SO_NOSIGPIPE`, and set `chmod(socketPath, 0600)`.
   - Update `acceptConnections()` to configure client timeouts (`SO_RCVTIMEO`/`SO_SNDTIMEO`) and `SO_NOSIGPIPE`, dispatching client reads concurrently.
   - Refactor `processRequestString()` to seamlessly accept both JSON-RPC 2.0 requests (`{"jsonrpc":"2.0","method":...}`) and CLI positional commands (`focus left`), returning structured JSON-RPC 2.0 responses.
   - Retain backward compatibility so that existing tests in `Tests/OmniCoreTests/IPCSocketTests.swift` pass with zero regressions.

---

## 6. Verification Method

To independently verify these findings and recommendations:

1. **Inspect Existing Socket Implementation**:
   ```bash
   cat Sources/OmniCore/IPCSocketServer.swift | grep -n "chmod"  # Confirms 0 matches
   cat Sources/OmniCore/IPCSocketServer.swift | grep -n "NOSIGPIPE"  # Confirms 0 matches
   cat Sources/OmniCore/IPCSocketServer.swift | grep -n "jsonrpc"  # Confirms 0 matches
   ```
2. **Verify Existing Tests Pass**:
   ```bash
   swift test --filter IPCSocketTests
   ```
3. **Verify Build Integrity Under Swift 6**:
   ```bash
   swift build
   ```
4. **Inspect Handoff & Dispatch**:
   - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_1/handoff.md`
   - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_gen4_1/DISPATCH.md`
