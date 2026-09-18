import Foundation
import CoreGraphics
import OmniBridge

// MARK: - UniversalOwnerStatus

public enum UniversalOwnerStatus: String, Sendable, Codable, Equatable {
    case claimed
    case unentitled
    case error
    case unknown
}

// MARK: - WindowServerAuthStatus

public struct WindowServerAuthStatus: Sendable, Codable, Equatable {
    public let connectionID: Int32
    public let clientPID: Int32
    public let serverPID: Int32?
    public let isConnectionActive: Bool
    public let universalOwnerStatus: UniversalOwnerStatus
    public let securityNotes: String
    public let hasUniversalOwnerCapability: Bool?
    public let auxiliaryDelegationActivated: Bool?

    public init(
        connectionID: Int32,
        clientPID: Int32,
        serverPID: Int32? = nil,
        isConnectionActive: Bool,
        universalOwnerStatus: UniversalOwnerStatus,
        securityNotes: String,
        hasUniversalOwnerCapability: Bool? = nil,
        auxiliaryDelegationActivated: Bool? = nil
    ) {
        self.connectionID = connectionID
        self.clientPID = clientPID
        self.serverPID = serverPID
        self.isConnectionActive = isConnectionActive
        self.universalOwnerStatus = universalOwnerStatus
        self.securityNotes = securityNotes
        self.hasUniversalOwnerCapability = hasUniversalOwnerCapability
        self.auxiliaryDelegationActivated = auxiliaryDelegationActivated
    }
}

// MARK: - WindowServerAuthenticator

public final class WindowServerAuthenticator: Sendable {
    public let connection: WindowServerConnection

    public init(connection: WindowServerConnection = WindowServerConnection()) {
        self.connection = connection
    }

    /// Checks the Universal Owner status for this connection.
    public func getAuthStatus(simulateEntitlement: Bool = false) -> WindowServerAuthStatus {
        let cid = connection.connectionID
        let active = connection.isActive
        let pid = Int32(ProcessInfo.processInfo.processIdentifier)

        if simulateEntitlement {
            return WindowServerAuthStatus(
                connectionID: cid,
                clientPID: pid,
                serverPID: nil,
                isConnectionActive: active,
                universalOwnerStatus: .claimed,
                securityNotes: "Simulated Universal Owner authorization",
                hasUniversalOwnerCapability: true,
                auxiliaryDelegationActivated: true
            )
        }

        let isOwner = OmniBridge_IsUniversalOwner(cid)
        let status: UniversalOwnerStatus = isOwner ? .claimed : .unentitled
        let notes = isOwner ?
            "Universal Owner claimed (entitled or SIP/AMFI relaxed)" :
            "Unentitled: requires com.apple.private.skylight.universal-owner or amfi_get_out_of_my_way=1"

        return WindowServerAuthStatus(
            connectionID: cid,
            clientPID: pid,
            serverPID: nil,
            isConnectionActive: active,
            universalOwnerStatus: status,
            securityNotes: notes,
            hasUniversalOwnerCapability: isOwner,
            auxiliaryDelegationActivated: false
        )
    }

    /// Attempts to claim Universal Ownership with WindowServer via `SLSSetUniversalOwner`.
    @discardableResult
    public func claimUniversalOwner() -> Result<Void, OmniError> {
        let cid = connection.connectionID
        guard cid > 0 else { return .failure(.invalidConnection) }

        let err = OmniBridge_SetUniversalOwner(cid)
        if err == .success {
            return .success(())
        } else {
            return .failure(.windowServerRejected(operation: "SLSSetUniversalOwner", status: err.rawValue))
        }
    }
}
