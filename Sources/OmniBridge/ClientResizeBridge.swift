// Sources/OmniBridge/ClientResizeBridge.swift
import Foundation
@_exported import OmniBridgeC

public enum ClientResizeError: Int32, Error, Sendable, Equatable {
    case success = 0
    case invalidArgument = -25201
    case invalidUIElement = -25202
    case cannotComplete = -25204
    case attributeUnsupported = -25205
    case notImplemented = -25206
    case apiDisabled = -25211
    case machError = -25299
    case timeout = -25298
    case windowNotFound = -25297
    case invalidPort = -25296
    case unknown = -25295

    public static func from(rawStatus: kern_return_t) -> ClientResizeError {
        switch rawStatus {
        case 0:
            return .success
        case -25201, 4: // KERN_INVALID_ARGUMENT = 4
            return .invalidArgument
        case -25202:
            return .invalidUIElement
        case -25204:
            return .cannotComplete
        case -25205:
            return .attributeUnsupported
        case -25206:
            return .notImplemented
        case -25211:
            return .apiDisabled
        case 0x10000004, 0x10004003: // MACH_SEND_TIMED_OUT, MACH_RCV_TIMED_OUT
            return .timeout
        default:
            return .machError
        }
    }
}

extension Result where Success == Void, Failure: Equatable {
    public static func == (lhs: Result<Void, Failure>, rhs: Result<Void, Failure>) -> Bool {
        switch (lhs, rhs) {
        case (.success, .success): return true
        case (.failure(let e1), .failure(let e2)): return e1 == e2
        default: return false
        }
    }
}

/// Dispatches a raw Mach MIG message directly to the target application's "com.apple.axserver" port
/// (Routine 860005: _XSetAttributeValue for "AXSize") to command the target process to execute
/// -[NSWindow setFrame:display:] and reallocate its backing surface at 1:1 crisp native resolution.
///
/// Completely bypasses public HIServices / public Accessibility mutation APIs.
///
/// - Parameters:
///   - port: Cached Mach send right to "com.apple.axserver" (or MACH_PORT_NULL to auto-lookup).
///   - pid: Target application process ID.
///   - windowID: Target WindowServer window ID.
///   - width: Requested width in points.
///   - height: Requested height in points.
///   - timeoutMs: Millisecond timeout. If 0, operates in non-blocking async fire-and-forget mode.
/// - Returns: .success(()) on success, or a .failure(ClientResizeError).
@discardableResult
public func resizeClientWindowDirect(
    port: mach_port_t,
    pid: pid_t,
    windowID: UInt32,
    width: Double,
    height: Double,
    timeoutMs: UInt32 = 250
) -> Result<Void, ClientResizeError> {
    guard pid > 0 else {
        return .failure(.invalidArgument)
    }
    guard width > 0.0, height > 0.0,
          !width.isNaN, !height.isNaN,
          !width.isInfinite, !height.isInfinite else {
        return .failure(.invalidArgument)
    }

    let status = OmniBridge_SendClientResizeMachMsg(
        port,
        pid,
        windowID,
        width,
        height,
        timeoutMs
    )

    if status == 0 {
        return .success(())
    } else {
        return .failure(ClientResizeError.from(rawStatus: status))
    }
}

/// Dispatches a raw Mach MIG message directly to the target application's "com.apple.axserver" port
/// (Routine 860005: _XSetAttributeValue for "AXSize") with automatic Mach port lookup.
///
/// - Parameters:
///   - pid: Target application process ID.
///   - windowID: Target WindowServer window ID.
///   - width: Requested width in points.
///   - height: Requested height in points.
///   - timeoutMs: Millisecond timeout. If 0, operates in non-blocking async fire-and-forget mode.
/// - Returns: .success(()) on success, or a .failure(ClientResizeError).
@discardableResult
public func resizeClientWindowDirect(
    pid: pid_t,
    windowID: UInt32,
    width: Double,
    height: Double,
    timeoutMs: UInt32 = 250
) -> Result<Void, ClientResizeError> {
    return resizeClientWindowDirect(
        port: mach_port_t(MACH_PORT_NULL),
        pid: pid,
        windowID: windowID,
        width: width,
        height: height,
        timeoutMs: timeoutMs
    )
}
