import Foundation
import CoreGraphics
import OmniBridge

// MARK: - WindowTransactionContext

/// A non-copyable, thread-bound context for batching window operations within an atomic WindowServer transaction.
public struct WindowTransactionContext: ~Copyable {
    private var rawTxn: UnsafeMutableRawPointer?
    private var isValid: Bool = true
    private(set) public var firstError: OmniError?

    init(rawTxn: UnsafeMutableRawPointer) {
        self.rawTxn = rawTxn
        self.isValid = true
        self.firstError = nil
    }

    mutating func invalidate() {
        self.isValid = false
        self.rawTxn = nil
    }

    public mutating func setTransform(wid: UInt32, transform: CGAffineTransform, flags: UInt32 = 0) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "setTransform: transaction invalidated", underlying: nil))
            return
        }
        let status = withUnsafePointer(to: transform) { ptr in
            OmniBridge_TransactionSetWindowTransform(txn, wid, flags, 0, ptr)
        }
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionSetWindowTransform", underlying: status))
        }
    }

    public mutating func setAlpha(wid: UInt32, alpha: Float) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "setAlpha: transaction invalidated", underlying: nil))
            return
        }
        let safeAlpha: Float = alpha.isNaN ? 1.0 : max(0.0, min(1.0, alpha))
        let status = OmniBridge_TransactionSetWindowAlpha(txn, wid, safeAlpha)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionSetWindowAlpha", underlying: status))
        }
    }

    public mutating func order(wid: UInt32, mode: WindowOrderMode, relativeTo relWid: UInt32 = 0) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "order: transaction invalidated", underlying: nil))
            return
        }
        let status = OmniBridge_TransactionOrderWindow(txn, wid, mode.rawOrder, relWid)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionOrderWindow", underlying: status))
        }
    }

    public mutating func orderWindow(wid: UInt32, mode: WindowOrderMode, relativeTo relWid: UInt32 = 0) {
        order(wid: wid, mode: mode, relativeTo: relWid)
    }

    public mutating func moveWindows(_ windowIDs: [UInt32], toSpace spaceID: UInt64) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "moveWindows: transaction invalidated", underlying: nil))
            return
        }
        guard !windowIDs.isEmpty else { return }
        let cfArray = windowIDs.map { NSNumber(value: $0) } as CFArray
        OmniBridge_TransactionMoveWindowsToSpace(txn, cfArray, spaceID)
    }

    public mutating func moveWindow(wid: UInt32, toSpace spaceID: UInt64) {
        moveWindows([wid], toSpace: spaceID)
    }

    public mutating func setSystemLevel(wid: UInt32, level: Int32) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "setSystemLevel: transaction invalidated", underlying: nil))
            return
        }
        let status = OmniBridge_TransactionSetWindowSystemLevel(txn, wid, level)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionSetWindowSystemLevel", underlying: status))
        }
    }

    public mutating func setLockedBounds(wid: UInt32, bounds: CGRect) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "setLockedBounds: transaction invalidated", underlying: nil))
            return
        }
        let status = OmniBridge_TransactionSetWindowLockedBounds(txn, wid, bounds)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionSetWindowLockedBounds", underlying: status))
        }
    }

    /// Sets a window's bounds with automatic hardware scale downscaling via SLSTransactionSetWindowTransform
    /// whenever the window's physical size exceeds target bounds.
    /// Atomically locks the window's position to targetBounds and scales the compositor backing surface so it fits strictly into targetBounds.
    public mutating func setTile(wid: UInt32, targetBounds: CGRect, physicalSize: CGSize? = nil) {
        guard isValid, self.rawTxn != nil else {
            recordError(.transactionFailure(operation: "setTile: transaction invalidated", underlying: nil))
            return
        }

        // 1. Atomically lock window geometry to target tile bounds
        setLockedBounds(wid: wid, bounds: targetBounds)

        // 2. Apply hardware scale affine transform directly to backing surface if oversized
        if let phys = physicalSize, phys.width > 0, phys.height > 0,
           (phys.width > targetBounds.size.width || phys.height > targetBounds.size.height) {
            let scaleX = max(0.001, min(1.0, targetBounds.size.width / max(1.0, phys.width)))
            let scaleY = max(0.001, min(1.0, targetBounds.size.height / max(1.0, phys.height)))
            let transform = CGAffineTransform(scaleX: scaleX, y: scaleY)
            setTransform(wid: wid, transform: transform)
        } else {
            // Fitting window: restore identity transform so backing surface renders unscaled
            setTransform(wid: wid, transform: .identity)
        }
    }

    /// Computes the complete affine transform from local window coordinates (0, 0)
    /// to screen coordinate space, accounting for origin translation and hardware scale downscaling.
    public static func screenTransform(targetBounds: CGRect, physicalSize: CGSize? = nil) -> CGAffineTransform {
        if let phys = physicalSize, phys.width > 0, phys.height > 0,
           (phys.width > targetBounds.size.width || phys.height > targetBounds.size.height) {
            let scaleX = max(0.001, min(1.0, targetBounds.size.width / max(1.0, phys.width)))
            let scaleY = max(0.001, min(1.0, targetBounds.size.height / max(1.0, phys.height)))
            return CGAffineTransform(scaleX: scaleX, y: scaleY)
                .concatenating(CGAffineTransform(translationX: targetBounds.origin.x, y: targetBounds.origin.y))
        } else {
            return CGAffineTransform(translationX: targetBounds.origin.x, y: targetBounds.origin.y)
        }
    }

    // MARK: - Explicit Throwing Variants

    /// Throwing variant of `setTransform`.
    public mutating func setTransformThrowing(wid: UInt32, transform: CGAffineTransform, flags: UInt32 = 0) throws {
        setTransform(wid: wid, transform: transform, flags: flags)
        try checkError()
    }

    /// Throwing variant of `setAlpha`.
    public mutating func setAlphaThrowing(wid: UInt32, alpha: Float) throws {
        setAlpha(wid: wid, alpha: alpha)
        try checkError()
    }

    /// Throwing variant of `order`.
    public mutating func orderThrowing(wid: UInt32, mode: WindowOrderMode, relativeTo relWid: UInt32 = 0) throws {
        order(wid: wid, mode: mode, relativeTo: relWid)
        try checkError()
    }

    /// Throwing variant of `orderWindow`.
    public mutating func orderWindowThrowing(wid: UInt32, mode: WindowOrderMode, relativeTo relWid: UInt32 = 0) throws {
        orderWindow(wid: wid, mode: mode, relativeTo: relWid)
        try checkError()
    }

    /// Throwing variant of `moveWindows`.
    public mutating func moveWindowsThrowing(_ windowIDs: [UInt32], toSpace spaceID: UInt64) throws {
        moveWindows(windowIDs, toSpace: spaceID)
        try checkError()
    }

    /// Throwing variant of `moveWindow`.
    public mutating func moveWindowThrowing(wid: UInt32, toSpace spaceID: UInt64) throws {
        moveWindow(wid: wid, toSpace: spaceID)
        try checkError()
    }

    /// Throwing variant of `setSystemLevel`.
    public mutating func setSystemLevelThrowing(wid: UInt32, level: Int32) throws {
        setSystemLevel(wid: wid, level: level)
        try checkError()
    }

    /// Throwing variant of `setLockedBounds`.
    public mutating func setLockedBoundsThrowing(wid: UInt32, bounds: CGRect) throws {
        setLockedBounds(wid: wid, bounds: bounds)
        try checkError()
    }

    /// Throwing variant of `setTile`.
    public mutating func setTileThrowing(wid: UInt32, targetBounds: CGRect, physicalSize: CGSize? = nil) throws {
        setTile(wid: wid, targetBounds: targetBounds, physicalSize: physicalSize)
        try checkError()
    }

    public func checkError() throws {
        if let err = firstError {
            throw err
        }
    }

    private mutating func recordError(_ error: OmniError) {
        if firstError == nil {
            firstError = error
        }
    }
}

// MARK: - Scoped Transaction Extension on WindowServerConnection

extension WindowServerConnection {
    @discardableResult
    public func withTransaction<R>(
        synchronous: Bool = false,
        _ body: (inout WindowTransactionContext) throws -> R
    ) throws -> R {
        try validate()

        guard let rawTxn = OmniBridge_TransactionCreate(self.connectionID) else {
            throw OmniError.transactionFailure(
                operation: "OmniBridge_TransactionCreate: failed to allocate transaction buffer",
                underlying: nil
            )
        }

        var committed = false
        defer {
            if !committed {
                Unmanaged<CFTypeRef>.fromOpaque(rawTxn).release()
            }
        }

        var context = WindowTransactionContext(rawTxn: rawTxn)
        let result = try body(&context)

        try context.checkError()
        context.invalidate()

        let commitStatus = OmniBridge_TransactionCommit(rawTxn, synchronous ? 1 : 0)
        Unmanaged<CFTypeRef>.fromOpaque(rawTxn).release()
        committed = true

        guard commitStatus == .success else {
            throw OmniError.transactionFailure(
                operation: "OmniBridge_TransactionCommit",
                underlying: commitStatus
            )
        }

        return result
    }
}
