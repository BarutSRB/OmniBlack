import Foundation
import OmniBridge

/// Events originating from macOS Mach MIG Dock requests (96500–96551).
public enum DockMIGEvent: Sendable, Equatable {
    case bounce(bundleID: String, operation: Int32)
    case minimize(wid: UInt32, title: String, txId: Int32)
    case restore(wid: UInt32, orderWid: UInt32, operation: Int32, txId: Int32)
    case setDesktop(displayID: UInt32, spaceUUID: String, path: String)
}

/// Internal thread-safe bridge state coordinating between C responder threads and Swift consumers.
final class MachDockServerBridgeState: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [UUID: AsyncStream<DockMIGEvent>.Continuation] = [:]
    private var eventHandler: (@Sendable (DockMIGEvent) -> Void)?
    private var desktopResolver: (@Sendable (UInt32, String) -> String?)?

    init() {}

    func addContinuation(_ continuation: AsyncStream<DockMIGEvent>.Continuation, id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        continuations[id] = continuation
    }

    func removeContinuation(id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        continuations.removeValue(forKey: id)
    }

    func setEventHandler(_ handler: (@Sendable (DockMIGEvent) -> Void)?) {
        lock.lock()
        defer { lock.unlock() }
        eventHandler = handler
    }

    func setDesktopResolver(_ resolver: (@Sendable (UInt32, String) -> String?)?) {
        lock.lock()
        defer { lock.unlock() }
        desktopResolver = resolver
    }

    func yield(_ event: DockMIGEvent) {
        lock.lock()
        let activeContinuations = Array(continuations.values)
        let handler = eventHandler
        lock.unlock()

        for continuation in activeContinuations {
            continuation.yield(event)
        }
        handler?(event)
    }

    func resolveDesktop(displayID: UInt32, spaceUUID: String) -> UnsafePointer<CChar>? {
        lock.lock()
        let resolver = desktopResolver
        lock.unlock()

        guard let resolver, let path = resolver(displayID, spaceUUID) else {
            return nil
        }

        return path.withCString { cString in
            guard let dup = strdup(cString) else { return nil }
            return UnsafePointer(dup)
        }
    }

    func finishAll() {
        lock.lock()
        let activeContinuations = Array(continuations.values)
        continuations.removeAll()
        eventHandler = nil
        desktopResolver = nil
        lock.unlock()

        for continuation in activeContinuations {
            continuation.finish()
        }
    }
}

// MARK: - C Callback Trampolines

private func migBounceTrampoline(bundleIDPtr: UnsafePointer<CChar>?, op: Int32, userData: UnsafeMutableRawPointer?) {
    guard let userData else { return }
    let state = Unmanaged<MachDockServerBridgeState>.fromOpaque(userData).takeUnretainedValue()
    let bundleID = bundleIDPtr != nil ? String(cString: bundleIDPtr!) : ""
    state.yield(.bounce(bundleID: bundleID, operation: op))
}

private func migMinimizeTrampoline(wid: UInt32, titlePtr: UnsafePointer<CChar>?, txId: Int32, userData: UnsafeMutableRawPointer?) {
    guard let userData else { return }
    let state = Unmanaged<MachDockServerBridgeState>.fromOpaque(userData).takeUnretainedValue()
    let title = titlePtr != nil ? String(cString: titlePtr!) : ""
    state.yield(.minimize(wid: wid, title: title, txId: txId))
}

private func migRestoreTrampoline(wid: UInt32, orderWid: UInt32, op: Int32, txId: Int32, userData: UnsafeMutableRawPointer?) {
    guard let userData else { return }
    let state = Unmanaged<MachDockServerBridgeState>.fromOpaque(userData).takeUnretainedValue()
    state.yield(.restore(wid: wid, orderWid: orderWid, operation: op, txId: txId))
}

private func migGetDesktopTrampoline(displayId: UInt32, spaceUUIDPtr: UnsafePointer<CChar>?, userData: UnsafeMutableRawPointer?) -> UnsafePointer<CChar>? {
    guard let userData else { return nil }
    let state = Unmanaged<MachDockServerBridgeState>.fromOpaque(userData).takeUnretainedValue()
    let spaceUUID = spaceUUIDPtr != nil ? String(cString: spaceUUIDPtr!) : ""
    return state.resolveDesktop(displayID: displayId, spaceUUID: spaceUUID)
}

private func migSetDesktopTrampoline(displayId: UInt32, spaceUUIDPtr: UnsafePointer<CChar>?, pathPtr: UnsafePointer<CChar>?, userData: UnsafeMutableRawPointer?) {
    guard let userData else { return }
    let state = Unmanaged<MachDockServerBridgeState>.fromOpaque(userData).takeUnretainedValue()
    let spaceUUID = spaceUUIDPtr != nil ? String(cString: spaceUUIDPtr!) : ""
    let path = pathPtr != nil ? String(cString: pathPtr!) : ""
    state.yield(.setDesktop(displayID: displayId, spaceUUID: spaceUUID, path: path))
}

/// Swift actor orchestrating the Mach IPC responder for `com.apple.dock.server`.
///
/// When Apple's `Dock.app` is permanently unloaded from `launchd`, applications calling
/// classical Dock MIG routines (96500–96551) over Mach ports will hang or crash unless
/// an active responder is bound to `com.apple.dock.server`.
///
/// `MachDockServer` claims the bootstrap port, handles all 52 routines, and exposes
/// real event streams and callbacks for bounce, minimize, restore, and desktop operations.
public actor MachDockServer {
    public private(set) var isRunning: Bool = false
    public private(set) var serverPort: mach_port_t = 0
    public nonisolated let serviceName: String

    private let bridgeState = MachDockServerBridgeState()

    public init(serviceName: String = DOCK_SERVICE_NAME) {
        self.serviceName = serviceName
    }

    /// Exposes an AsyncStream of incoming Dock MIG events for the window manager daemon.
    public func events() -> AsyncStream<DockMIGEvent> {
        let id = UUID()
        let state = self.bridgeState
        return AsyncStream { continuation in
            continuation.onTermination = { _ in
                state.removeContinuation(id: id)
            }
            state.addContinuation(continuation, id: id)
        }
    }

    /// Sets a callback handler for incoming Dock MIG events.
    public func setEventHandler(_ handler: (@Sendable (DockMIGEvent) -> Void)?) {
        bridgeState.setEventHandler(handler)
    }

    /// Sets a resolver for Desktop wallpaper requests.
    public func setDesktopPathResolver(_ resolver: (@Sendable (UInt32, String) -> String?)?) {
        bridgeState.setDesktopResolver(resolver)
    }

    /// Starts the background Mach responder server and registers MIG callbacks.
    public func start() throws {
        guard !isRunning else { return }

        var callbacks = OmniMIGCallbacks(
            bounce: migBounceTrampoline,
            minimize: migMinimizeTrampoline,
            restore: migRestoreTrampoline,
            getDesktop: migGetDesktopTrampoline,
            setDesktop: migSetDesktopTrampoline
        )

        let statePtr = Unmanaged.passUnretained(bridgeState).toOpaque()
        OmniBridge_SetMIGCallbacks(&callbacks, statePtr)

        var port: mach_port_t = 0
        let status = OmniBridge_StartDockMachServer(serviceName, &port)
        guard status == 0 else {
            OmniBridge_ClearMIGCallbacks()
            throw OmniError.connectionFailure(
                reason: "Failed to start Mach dock dummy server for \(serviceName)",
                code: kern_return_t(status)
            )
        }

        self.serverPort = port
        self.isRunning = true
    }

    /// Stops the Mach responder server and unregisters callbacks.
    public func stop() {
        guard isRunning else { return }
        OmniBridge_ClearMIGCallbacks()
        OmniBridge_StopDockMachServer()
        bridgeState.finishAll()
        self.isRunning = false
        self.serverPort = 0
    }

    deinit {
        OmniBridge_ClearMIGCallbacks()
        OmniBridge_StopDockMachServer()
        bridgeState.finishAll()
    }
}
