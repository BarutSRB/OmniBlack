import Foundation
import CoreGraphics
import Darwin

// MARK: - WindowOrderMode

/// Window z-order positioning relative to other windows or the screen.
public enum WindowOrderMode: Int32, Sendable, Hashable, Equatable, Codable, CaseIterable, CustomStringConvertible {
    /// Positions the window directly above the reference window (or to top if relWid is 0).
    case above = 1
    /// Positions the window directly below the reference window.
    case below = -1
    /// Orders the window out of the screen display list (hides window).
    case out = 0

    /// Convenience alias for ordering a window onto the screen.
    public static let orderIn: WindowOrderMode = .above

    /// Raw 32-bit order mode integer passed to SkyLight / OmniBridge.
    public var rawOrder: Int32 {
        self.rawValue
    }

    public var description: String {
        switch self {
        case .above: return "above"
        case .below: return "below"
        case .out: return "out"
        }
    }
}

// MARK: - SpaceType

/// The architectural type of a macOS managed space.
public enum SpaceType: Int, Sendable, Hashable, Equatable, Codable, CaseIterable, CustomStringConvertible {
    /// Standard user desktop workspace (`kCGSSpaceUser`).
    case user = 0
    /// Native full-screen application workspace (`kCGSSpaceFullscreen`).
    case fullscreen = 2
    /// System-reserved space (e.g. Dashboard or system overlays).
    case system = 3
    /// Split-view or Stage Manager tiled workspace (`kCGSSpaceTiled`).
    case tiled = 4
    /// Uncatalogued or future space type.
    case unknown = -1

    public init(rawValue: Int) {
        switch rawValue {
        case 0: self = .user
        case 2: self = .fullscreen
        case 3: self = .system
        case 4: self = .tiled
        default: self = .unknown
        }
    }

    public var description: String {
        switch self {
        case .user: return "user"
        case .fullscreen: return "fullscreen"
        case .system: return "system"
        case .tiled: return "tiled"
        case .unknown: return "unknown"
        }
    }
}

// MARK: - SpaceInfo

/// Information about a macOS managed space (workspace/desktop).
public struct SpaceInfo: Sendable, Hashable, Equatable, Identifiable, Codable, CustomStringConvertible {
    public let id: UInt64
    public let type: SpaceType
    public let displayUUID: String
    public let isCurrent: Bool
    public let managedSpaceID: Int
    public let uuid: String?

    public var isActive: Bool { isCurrent }
    public var spaceID: UInt64 { id }

    public init(
        id: UInt64,
        type: SpaceType,
        displayUUID: String,
        isCurrent: Bool,
        managedSpaceID: Int = 0,
        uuid: String? = nil
    ) {
        self.id = id
        self.type = type
        self.displayUUID = displayUUID
        self.isCurrent = isCurrent
        self.managedSpaceID = managedSpaceID
        self.uuid = uuid
    }

    public var description: String {
        "SpaceInfo(id: \(id), type: .\(type), current: \(isCurrent), display: \(displayUUID.prefix(8))...)"
    }
}

// MARK: - DisplayInfo

/// Information about a physical or virtual display managed by WindowServer.
public struct DisplayInfo: Sendable, Hashable, Equatable, Identifiable, Codable, CustomStringConvertible {
    public let id: CGDirectDisplayID
    public let uuid: String
    public let bounds: CGRect
    public let currentSpaceID: UInt64
    public let spaces: [SpaceInfo]

    public var displayID: CGDirectDisplayID { id }

    public init(
        id: CGDirectDisplayID,
        uuid: String,
        bounds: CGRect,
        currentSpaceID: UInt64,
        spaces: [SpaceInfo]
    ) {
        self.id = id
        self.uuid = uuid
        self.bounds = bounds
        self.currentSpaceID = currentSpaceID
        self.spaces = spaces
    }

    public var description: String {
        "DisplayInfo(id: \(id), bounds: \(bounds), currentSpace: \(currentSpaceID), spaces: \(spaces.count))"
    }
}

// MARK: - SpacesQueryResult

public struct SpacesQueryResult: Codable, Sendable, Equatable {
    public let activeSpaceID: UInt64
    public let displays: [DisplayInfo]

    public init(activeSpaceID: UInt64, displays: [DisplayInfo]) {
        self.activeSpaceID = activeSpaceID
        self.displays = displays
    }
}

// MARK: - WindowInfo

public struct WindowInfo: Sendable, Hashable, Equatable, Identifiable, Codable, CustomStringConvertible {
    public let id: UInt32
    public let owningPID: pid_t
    public let level: Int32
    public let bounds: CGRect
    public let title: String?

    public var windowID: UInt32 { id }
    public var pid: pid_t { owningPID }
    public var ownerPID: pid_t { owningPID }
    public var frame: CGRect { bounds }

    public init(
        id: UInt32,
        owningPID: pid_t,
        level: Int32,
        bounds: CGRect,
        title: String? = nil
    ) {
        self.id = id
        self.owningPID = owningPID
        self.level = level
        self.bounds = bounds
        self.title = title
    }

    public var description: String {
        let titleStr = title.map { "\"\($0)\"" } ?? "nil"
        return "WindowInfo(id: \(id), pid: \(owningPID), level: \(level), bounds: \(bounds), title: \(titleStr))"
    }
}

// MARK: - OmniError

/// Structured error model for OmniBlack operations.
public enum OmniError: Error, Sendable, Equatable, CustomStringConvertible, LocalizedError {
    case invalidConnection
    case connectionFailure(reason: String, code: kern_return_t? = nil)
    case querySpacesFailed
    case spaceQueryFailure(reason: String, underlying: CGError? = nil)
    case parseSpacesFailed(String)
    case windowQueryFailed
    case windowQueryFailure(windowID: UInt32, underlying: CGError? = nil, reason: String)
    case windowOperationFailed(wid: UInt32, error: CGError)
    case transactionCreationFailed
    case transactionCommitFailed(error: CGError)
    case transactionFailure(operation: String, underlying: CGError? = nil)
    case invalidArgument(reason: String)
    case machLookupFailure(service: String, status: kern_return_t)
    case machMessageFailure(status: kern_return_t, reason: String)
    case windowServerRejected(operation: String, status: Int32)

    public static func invalidArgument(_ reason: String) -> OmniError {
        .invalidArgument(reason: reason)
    }

    public var description: String {
        switch self {
        case .invalidConnection:
            return "OmniError.invalidConnection: Invalid or inactive WindowServer connection"
        case .connectionFailure(let reason, let code):
            if let code = code {
                return "OmniError.connectionFailure: \(reason) (code: \(code))"
            }
            return "OmniError.connectionFailure: \(reason)"
        case .querySpacesFailed:
            return "OmniError.querySpacesFailed: Failed to query managed display spaces"
        case .spaceQueryFailure(let reason, let underlying):
            if let u = underlying {
                return "OmniError.spaceQueryFailure: \(reason) (CGError: \(u.rawValue))"
            }
            return "OmniError.spaceQueryFailure: \(reason)"
        case .parseSpacesFailed(let msg):
            return "OmniError.parseSpacesFailed: \(msg)"
        case .windowQueryFailed:
            return "OmniError.windowQueryFailed: Failed to query window hierarchy"
        case .windowQueryFailure(let wid, let underlying, let reason):
            return "OmniError.windowQueryFailure(wid: \(wid)): \(reason) (underlying: \(String(describing: underlying)))"
        case .windowOperationFailed(let wid, let err):
            return "OmniError.windowOperationFailed(wid: \(wid)): CGError \(err.rawValue)"
        case .transactionCreationFailed:
            return "OmniError.transactionCreationFailed: Failed to allocate WindowServer transaction buffer"
        case .transactionCommitFailed(let err):
            return "OmniError.transactionCommitFailed: Transaction commit failed with CGError \(err.rawValue)"
        case .transactionFailure(let op, let u):
            if let u = u {
                return "OmniError.transactionFailure: \(op) failed with CGError \(u.rawValue)"
            }
            return "OmniError.transactionFailure: \(op)"
        case .invalidArgument(let reason):
            return "OmniError.invalidArgument: \(reason)"
        case .machLookupFailure(let s, let st):
            return "OmniError.machLookupFailure: Service '\(s)' lookup failed with status \(st)"
        case .machMessageFailure(let st, let r):
            return "OmniError.machMessageFailure: Status \(st): \(r)"
        case .windowServerRejected(let op, let st):
            return "OmniError.windowServerRejected: Operation '\(op)' rejected by WindowServer (status: \(st))"
        }
    }

    public var errorDescription: String? {
        description
    }
}

/// Compatibility alias
public typealias DockError = OmniError
