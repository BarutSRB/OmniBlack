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

    /// Sets the server-side window corner clipping radius (opcode 0x69).
    public mutating func setCornerRadius(wid: UInt32, radius: Double) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "setCornerRadius: transaction invalidated", underlying: nil))
            return
        }
        let safeRadius = Float(max(0.0, radius))
        let status = OmniBridge_TransactionSetWindowCornerRadius(txn, wid, safeRadius)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionSetWindowCornerRadius", underlying: status))
        }
    }

    /// Sets the server-side window background content blur radius (opcode 0x86).
    public mutating func setContentBlurRadius(wid: UInt32, radius: Double) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "setContentBlurRadius: transaction invalidated", underlying: nil))
            return
        }
        let safeRadius = Float(max(0.0, radius))
        let status = OmniBridge_TransactionSetWindowContentBlurRadius(txn, wid, safeRadius)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionSetWindowContentBlurRadius", underlying: status))
        }
    }

    /// Sets the server-side window brightness multiplier (opcode 0x04).
    public mutating func setBrightness(wid: UInt32, brightness: Float) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "setBrightness: transaction invalidated", underlying: nil))
            return
        }
        let safeBrightness = brightness.isNaN ? 1.0 : max(0.0, min(1.0, brightness))
        let status = OmniBridge_TransactionSetWindowBrightness(txn, wid, safeBrightness)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionSetWindowBrightness", underlying: status))
        }
    }

    /// Moves a window and all windows attached to its WindowServer movement group by delta (dx, dy).
    public mutating func moveWindowWithGroup(wid: UInt32, delta: CGPoint) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "moveWindowWithGroup: transaction invalidated", underlying: nil))
            return
        }
        let status = OmniBridge_TransactionMoveWindowWithGroup(txn, wid, delta)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionMoveWindowWithGroup", underlying: status))
        }
    }

    /// Clears locked bounds on a window to release WindowServer bounds constraints.
    public mutating func clearLockedBounds(wid: UInt32) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "clearLockedBounds: transaction invalidated", underlying: nil))
            return
        }
        let status = OmniBridge_TransactionClearWindowLockedBounds(txn, wid)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionClearWindowLockedBounds", underlying: status))
        }
    }

    /// Sets the window obscuration trust bit atomically within the transaction (Opcode 0x8C).
    /// Trusted windows are permitted to obscure underlying surfaces without security penalty or redrawing stalls.
    public mutating func setTrustedForObscuring(wid: UInt32, isTrusted: Bool) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "setTrustedForObscuring: transaction invalidated", underlying: nil))
            return
        }
        let status = OmniBridge_TransactionSetWindowTrustedForObscuring(txn, wid, isTrusted)
        if status != .success && status != .notImplemented {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionSetWindowTrustedForObscuring", underlying: status))
        }
    }

    /// Attaches a hardware-accelerated direct-touch corner resize hit-testing region to a window (Opcode 0x8E).
    /// Binds CFSTR("kPkgCornerTouchResizeRegion") and triggers _PKGEventsWindowRegionsDidChange.
    public mutating func setTouchCornerResizeRegion(wid: UInt32, region: CFTypeRef) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "setTouchCornerResizeRegion: transaction invalidated", underlying: nil))
            return
        }
        let status = OmniBridge_TransactionSetWindowTouchCornerResizeRegion(txn, wid, region)
        if status != .success && status != .notImplemented {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionSetWindowTouchCornerResizeRegion", underlying: status))
        }
    }

    /// Convenience helper that creates a CGS region from a CGRect and attaches it as the touch corner resize region.
    public mutating func setTouchCornerResizeRect(wid: UInt32, cornerRect: CGRect) {
        var region: Unmanaged<CFTypeRef>?
        let status = OmniBridge_CreateRegionWithRect(cornerRect, &region)
        if status == .success, let r = region {
            let cf = r.takeRetainedValue()
            setTouchCornerResizeRegion(wid: wid, region: cf)
        } else {
            recordError(.transactionFailure(operation: "OmniBridge_CreateRegionWithRect", underlying: status))
        }
    }

    /// Sets a 3D transformation matrix directly on the window surface in WindowServer.
    public mutating func setTransform3D(wid: UInt32, transform3D: UnsafeRawPointer) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "setTransform3D: transaction invalidated", underlying: nil))
            return
        }
        let status = OmniBridge_TransactionSetWindowTransform3D(txn, wid, transform3D)
        if status != .success && status != .notImplemented {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionSetWindowTransform3D", underlying: status))
        }
    }

    /// Sets a window's bounds with native client layout resizing during steady-state tiling,
    /// eliminating texture squashing downscaling and restoring 1:1 crisp vector text rendering.
    ///
    /// During in-flight dynamic motion (120Hz continuous gestures), affine hardware scale transforms
    /// are retained for compositor frame pacing. On settle or steady state, native client view layout
    /// resizing is dispatched via ClientResizePipeline, and the transform is cleared to .identity.
    public mutating func setTile(
        wid: UInt32,
        targetBounds: CGRect,
        physicalSize: CGSize? = nil,
        pid: pid_t? = nil,
        dynamicMotion: Bool = false
    ) {
        guard isValid, self.rawTxn != nil else {
            recordError(.transactionFailure(operation: "setTile: transaction invalidated", underlying: nil))
            return
        }

        // 1. Atomically lock window geometry to target tile bounds in WindowServer
        setLockedBounds(wid: wid, bounds: targetBounds)

        if dynamicMotion {
            // In-flight dynamic motion (120Hz gestures): retain affine hardware scale for compositor frame pacing
            if let phys = physicalSize, phys.width > 0, phys.height > 0,
               (phys.width > targetBounds.size.width || phys.height > targetBounds.size.height) {
                let scaleX = max(0.001, min(1.0, targetBounds.size.width / max(1.0, phys.width)))
                let scaleY = max(0.001, min(1.0, targetBounds.size.height / max(1.0, phys.height)))
                let transform = CGAffineTransform(scaleX: scaleX, y: scaleY)
                setTransform(wid: wid, transform: transform)
            } else {
                setTransform(wid: wid, transform: .identity)
            }
        } else {
            // Steady state tiling: 1:1 crisp vector text rendering with zero texture squashing
            setTransform(wid: wid, transform: .identity)

            // Dispatch native client view layout resizing asynchronously via ClientResizePipeline
            var targetPID: pid_t = pid ?? 0
            if targetPID <= 0 {
                var ownerPID: Int32 = 0
                let cid = OmniBridge_GetConnectionID()
                if cid > 0 && OmniBridge_GetWindowOwner(cid, wid, &ownerPID) == .success && ownerPID > 0 {
                    targetPID = pid_t(ownerPID)
                }
            }

            if targetPID > 0 {
                ClientResizePipeline.shared.resizeAsyncFireAndForget(
                    pid: targetPID,
                    windowID: wid,
                    targetSize: targetBounds.size
                )
            }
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
    public mutating func setTileThrowing(
        wid: UInt32,
        targetBounds: CGRect,
        physicalSize: CGSize? = nil,
        pid: pid_t? = nil,
        dynamicMotion: Bool = false
    ) throws {
        setTile(
            wid: wid,
            targetBounds: targetBounds,
            physicalSize: physicalSize,
            pid: pid,
            dynamicMotion: dynamicMotion
        )
        try checkError()
    }

    /// Throwing variant of `moveWindowWithGroup`.
    public mutating func moveWindowWithGroupThrowing(wid: UInt32, delta: CGPoint) throws {
        moveWindowWithGroup(wid: wid, delta: delta)
        try checkError()
    }

    /// Throwing variant of `clearLockedBounds`.
    public mutating func clearLockedBoundsThrowing(wid: UInt32) throws {
        clearLockedBounds(wid: wid)
        try checkError()
    }

    /// Throwing variant of `setVisualFrame`.
    public mutating func setVisualFrameThrowing(
        wid: UInt32,
        visual: CGRect,
        real: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .relativeToFrame
    ) throws {
        setVisualFrame(wid: wid, visual: visual, real: real, physicalSize: physicalSize, semantics: semantics)
        try checkError()
    }

    /// Throwing variant of `setRestingFrame`.
    public mutating func setRestingFrameThrowing(
        wid: UInt32,
        frame: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .relativeToFrame
    ) throws {
        setRestingFrame(wid: wid, frame: frame, physicalSize: physicalSize, semantics: semantics)
        try checkError()
    }

    /// Throwing variant of `setTrustedForObscuring`.
    public mutating func setTrustedForObscuringThrowing(wid: UInt32, isTrusted: Bool) throws {
        setTrustedForObscuring(wid: wid, isTrusted: isTrusted)
        try checkError()
    }

    /// Throwing variant of `setTouchCornerResizeRegion`.
    public mutating func setTouchCornerResizeRegionThrowing(wid: UInt32, region: CFTypeRef) throws {
        setTouchCornerResizeRegion(wid: wid, region: region)
        try checkError()
    }

    /// Throwing variant of `setTouchCornerResizeRect`.
    public mutating func setTouchCornerResizeRectThrowing(wid: UInt32, cornerRect: CGRect) throws {
        setTouchCornerResizeRect(wid: wid, cornerRect: cornerRect)
        try checkError()
    }

    /// Throwing variant of `setTransform3D`.
    public mutating func setTransform3DThrowing(wid: UInt32, transform3D: UnsafeRawPointer) throws {
        setTransform3D(wid: wid, transform3D: transform3D)
        try checkError()
    }

    /// Throwing variant of `setCornerRadius`.
    public mutating func setCornerRadiusThrowing(wid: UInt32, radius: Double) throws {
        setCornerRadius(wid: wid, radius: radius)
        try checkError()
    }

    /// Throwing variant of `setContentBlurRadius`.
    public mutating func setContentBlurRadiusThrowing(wid: UInt32, radius: Double) throws {
        setContentBlurRadius(wid: wid, radius: radius)
        try checkError()
    }

    /// Throwing variant of `setBrightness`.
    public mutating func setBrightnessThrowing(wid: UInt32, brightness: Float) throws {
        setBrightness(wid: wid, brightness: brightness)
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

    /// Sets the window obscuration trust bit directly on the window in WindowServer (non-transaction).
    public func setTrustedForObscuring(wid: UInt32) throws {
        try validate()
        let status = OmniBridge_SetWindowTrustedForObscuring(self.connectionID, wid)
        if status != .success && status != .notImplemented {
            throw OmniError.windowOperationFailed(wid: wid, error: status)
        }
    }
}
