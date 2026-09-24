// Sources/OmniCore/ClientResizePipeline.swift
import Foundation
import CoreGraphics
import OmniBridge
import Darwin

extension mach_port_t {
    var isValid: Bool {
        return self != mach_port_t(MACH_PORT_NULL) && self != ~mach_port_t(0)
    }
}

/// A request to resize a specific client window via native Mach MIG IPC.
public struct WindowResizeRequest: Sendable, Equatable {
    public let pid: pid_t
    public let windowID: UInt32
    public let targetSize: CGSize
    public let timeoutMs: UInt32

    public init(pid: pid_t, windowID: UInt32, targetSize: CGSize, timeoutMs: UInt32 = 250) {
        self.pid = pid
        self.windowID = windowID
        self.targetSize = targetSize
        self.timeoutMs = timeoutMs
    }
}

/// The result of an individual client window resize operation.
public struct WindowResizeResult: Sendable, Equatable {
    public let windowID: UInt32
    public let pid: pid_t
    public let result: Result<Void, ClientResizeError>

    public init(windowID: UInt32, pid: pid_t, result: Result<Void, ClientResizeError>) {
        self.windowID = windowID
        self.pid = pid
        self.result = result
    }

    public static func == (lhs: WindowResizeResult, rhs: WindowResizeResult) -> Bool {
        if lhs.windowID != rhs.windowID || lhs.pid != rhs.pid { return false }
        switch (lhs.result, rhs.result) {
        case (.success, .success): return true
        case (.failure(let e1), .failure(let e2)): return e1 == e2
        default: return false
        }
    }

    public var isSuccess: Bool {
        switch result {
        case .success: return true
        case .failure: return false
        }
    }

    public var error: ClientResizeError? {
        switch result {
        case .success: return nil
        case .failure(let err): return err
        }
    }
}

/// The result of a grouped/batched multi-window resize operation.
public struct WindowResizeBatchResult: Sendable {
    public let results: [WindowResizeResult]
    public let totalDurationMs: Double

    public init(results: [WindowResizeResult], totalDurationMs: Double) {
        self.results = results
        self.totalDurationMs = totalDurationMs
    }

    public var allSucceeded: Bool {
        results.allSatisfy { $0.isSuccess }
    }

    public var successCount: Int {
        results.filter { $0.isSuccess }.count
    }

    public var failureCount: Int {
        results.filter { !$0.isSuccess }.count
    }
}

/// Thread-safe actor pipeline managing native client view layout resizing via raw Mach MIG IPC
/// ("com.apple.axserver", Routine 860005: _XSetAttributeValue).
///
/// Dispatches requests concurrently without blocking the main compositor thread, caches resolved
/// Mach ports, handles dead-name invalidation, and supports atomic/grouped multi-window updates.
public actor ClientResizePipeline {
    public static let shared = ClientResizePipeline()

    private var portCache: [pid_t: mach_port_t] = [:]

    public init() {}

    deinit {
        for (_, port) in portCache {
            if port.isValid {
                mach_port_deallocate(mach_task_self_, port)
            }
        }
    }

    /// Resolves and caches the Mach "com.apple.axserver" send right for target PID.
    public func portForPID(_ pid: pid_t) -> mach_port_t? {
        guard pid > 0 else { return nil }

        if let cached = portCache[pid], cached.isValid {
            return cached
        }

        var port: mach_port_t = mach_port_t(MACH_PORT_NULL)
        let kr = OmniBridge_LookupClientAXPort(pid, &port)
        if kr == 0 && port.isValid {
            portCache[pid] = port
            return port
        }
        return nil
    }

    /// Invalidates and releases the cached Mach port for target PID (e.g. on process termination or error).
    public func invalidatePort(for pid: pid_t) {
        if let port = portCache.removeValue(forKey: pid) {
            if port.isValid {
                mach_port_deallocate(mach_task_self_, port)
            }
        }
    }

    /// Clears all cached Mach ports.
    public func invalidateAllPorts() {
        for (_, port) in portCache {
            if port.isValid {
                mach_port_deallocate(mach_task_self_, port)
            }
        }
        portCache.removeAll()
    }

    /// Returns the number of currently cached ports.
    public var cachedPortCount: Int {
        return portCache.count
    }

    /// Dispatches a single client resize request.
    public func resize(request: WindowResizeRequest) async -> WindowResizeResult {
        let port = self.portForPID(request.pid) ?? mach_port_t(MACH_PORT_NULL)
        let res = resizeClientWindowDirect(
            port: port,
            pid: request.pid,
            windowID: request.windowID,
            width: request.targetSize.width,
            height: request.targetSize.height,
            timeoutMs: request.timeoutMs
        )
        if case .failure(let err) = res {
            if err == .invalidPort || err == .machError {
                self.invalidatePort(for: request.pid)
            }
        }
        return WindowResizeResult(windowID: request.windowID, pid: request.pid, result: res)
    }

    /// Dispatches a grouped batch of window resize requests concurrently across background tasks.
    /// Does not block the caller or main compositor thread.
    public func resizeBatch(_ requests: [WindowResizeRequest]) async -> WindowResizeBatchResult {
        let startTime = mach_absolute_time()
        guard !requests.isEmpty else {
            return WindowResizeBatchResult(results: [], totalDurationMs: 0.0)
        }

        // Pre-resolve ports
        var ports: [pid_t: mach_port_t] = [:]
        for req in requests {
            if ports[req.pid] == nil {
                if let p = self.portForPID(req.pid) {
                    ports[req.pid] = p
                }
            }
        }

        // Concurrently execute resize requests via structured concurrency
        let results = await withTaskGroup(of: WindowResizeResult.self) { group in
            for req in requests {
                let cachedPort = ports[req.pid] ?? mach_port_t(MACH_PORT_NULL)
                group.addTask {
                    let res = resizeClientWindowDirect(
                        port: cachedPort,
                        pid: req.pid,
                        windowID: req.windowID,
                        width: req.targetSize.width,
                        height: req.targetSize.height,
                        timeoutMs: req.timeoutMs
                    )
                    return WindowResizeResult(windowID: req.windowID, pid: req.pid, result: res)
                }
            }

            var batchResults: [WindowResizeResult] = []
            batchResults.reserveCapacity(requests.count)
            for await res in group {
                batchResults.append(res)
            }
            return batchResults
        }

        // Invalidate ports for failures
        for item in results {
            if case .failure(let err) = item.result {
                if err == .invalidPort || err == .machError {
                    self.invalidatePort(for: item.pid)
                }
            }
        }

        let elapsed = OmniBridge_HostTimeToSeconds(mach_absolute_time() - startTime) * 1000.0
        return WindowResizeBatchResult(results: results, totalDurationMs: elapsed)
    }

    /// Non-blocking fire-and-forget asynchronous resize dispatch (timeoutMs = 0).
    /// Resolves and leverages cached Mach port send rights to prevent port lookup overhead.
    public nonisolated func resizeAsyncFireAndForget(
        pid: pid_t,
        windowID: UInt32,
        targetSize: CGSize
    ) {
        guard pid > 0, targetSize.width > 0, targetSize.height > 0 else { return }
        Task {
            let port = await self.portForPID(pid) ?? mach_port_t(MACH_PORT_NULL)
            _ = resizeClientWindowDirect(
                port: port,
                pid: pid,
                windowID: windowID,
                width: targetSize.width,
                height: targetSize.height,
                timeoutMs: 0
            )
        }
    }
}
