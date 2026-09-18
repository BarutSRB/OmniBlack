import Foundation
import OmniBridge

/// Swift actor orchestrating the Mach IPC dummy responder for `com.apple.dock.server`.
///
/// When Apple's `Dock.app` is permanently unloaded from `launchd`, applications calling
/// classical Dock MIG routines (96500–96551) over Mach ports will hang or crash unless
/// an active responder is bound to `com.apple.dock.server`.
///
/// `MachDockServer` claims the bootstrap port and runs an asynchronous message loop
/// absorbing all 52 routines with RFC-compliant dummy and geometry responses.
public actor MachDockServer {
    public private(set) var isRunning: Bool = false
    public private(set) var serverPort: mach_port_t = 0
    public nonisolated let serviceName: String

    public init(serviceName: String = DOCK_SERVICE_NAME) {
        self.serviceName = serviceName
    }

    /// Starts the background Mach dummy responder server.
    public func start() throws {
        guard !isRunning else { return }

        var port: mach_port_t = 0
        let status = OmniBridge_StartDockMachServer(serviceName, &port)
        guard status == 0 else {
            throw OmniError.connectionFailure(reason: "Failed to start Mach dock dummy server for \(serviceName)", code: kern_return_t(status))
        }

        self.serverPort = port
        self.isRunning = true
    }

    /// Stops the Mach dummy responder server.
    public func stop() {
        guard isRunning else { return }
        OmniBridge_StopDockMachServer()
        self.isRunning = false
        self.serverPort = 0
    }

    deinit {
        if isRunning {
            OmniBridge_StopDockMachServer()
        }
    }
}
