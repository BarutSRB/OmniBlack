import Foundation
import CoreGraphics
import OmniBridge

/// A thread-safe, Sendable representation of an active WindowServer connection.
public struct WindowServerConnection: Sendable, Hashable, Equatable, Identifiable, CustomStringConvertible {

    /// The underlying 32-bit WindowServer connection identifier (`cid`).
    public let connectionID: Int32

    public var id: Int32 {
        connectionID
    }

    /// Initializes a connection using the default active WindowServer connection ID.
    public init() {
        self.connectionID = OmniBridge_GetConnectionID()
    }

    /// Initializes a connection with an explicit connection ID.
    public init(connectionID: Int32) {
        self.connectionID = connectionID
    }

    /// The default active WindowServer connection for the current process.
    public static var current: WindowServerConnection {
        WindowServerConnection()
    }

    /// Indicates whether the connection is active and valid (positive CID and SkyLight accessible).
    public var isActive: Bool {
        connectionID > 0 && OmniBridge_IsSkyLightLoaded()
    }

    /// Validates that the connection is active, throwing an error if invalid.
    public func validate() throws {
        guard connectionID > 0 else {
            throw OmniError.invalidConnection
        }
        guard OmniBridge_IsSkyLightLoaded() else {
            throw OmniError.connectionFailure(reason: "SkyLight framework symbols not loaded")
        }
    }

    public var description: String {
        "WindowServerConnection(cid: \(connectionID), active: \(isActive))"
    }
}
