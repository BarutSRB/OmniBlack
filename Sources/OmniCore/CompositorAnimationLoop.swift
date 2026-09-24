import Foundation
import CoreGraphics
import QuartzCore
import OmniBridge

// =============================================================================
// MARK: - Active Border Track Info & Commit Record
// =============================================================================

/// Encapsulates the tracking parameters of the currently focused border window.
public struct ActiveBorderTrackInfo: Sendable, Equatable {
    public let targetWindowID: UInt32
    public let borderWindowID: UInt32
    public let borderRealFrame: CGRect
    public let rimWidth: CGFloat
    public let backingScale: CGFloat

    public init(
        targetWindowID: UInt32,
        borderWindowID: UInt32,
        borderRealFrame: CGRect,
        rimWidth: CGFloat,
        backingScale: CGFloat
    ) {
        self.targetWindowID = targetWindowID
        self.borderWindowID = borderWindowID
        self.borderRealFrame = borderRealFrame
        self.rimWidth = rimWidth
        self.backingScale = backingScale
    }
}

/// Inspection record published during transaction commit for unit testing and diagnostics.
public struct CompositorCommitRecord: Sendable, Equatable {
    public let windowTransforms: [UInt32: CGAffineTransform]
    public let borderTransform: (wid: UInt32, transform: CGAffineTransform)?
    public let windowAlphas: [UInt32: Float]
    public let presentedFrames: [UInt32: CGRect]

    public init(
        windowTransforms: [UInt32: CGAffineTransform],
        borderTransform: (wid: UInt32, transform: CGAffineTransform)?,
        windowAlphas: [UInt32: Float],
        presentedFrames: [UInt32: CGRect]
    ) {
        self.windowTransforms = windowTransforms
        self.borderTransform = borderTransform
        self.windowAlphas = windowAlphas
        self.presentedFrames = presentedFrames
    }

    public static func == (lhs: CompositorCommitRecord, rhs: CompositorCommitRecord) -> Bool {
        guard lhs.windowTransforms == rhs.windowTransforms,
              lhs.windowAlphas == rhs.windowAlphas,
              lhs.presentedFrames == rhs.presentedFrames else {
            return false
        }
        if let lb = lhs.borderTransform, let rb = rhs.borderTransform {
            return lb.wid == rb.wid && lb.transform == rb.transform
        }
        return lhs.borderTransform == nil && rhs.borderTransform == nil
    }
}

// =============================================================================
// MARK: - CompositorAnimationLoop
// =============================================================================

/// Coordinates 120Hz / VBlank display-synchronized animation ticks across
/// HyprlandPhysicsEngine, OverviewLayoutEngine, and WorkspaceSwipeCoordinator,
/// atomically committing window transformations to WindowServer via SLSTransaction.
public final class CompositorAnimationLoop: @unchecked Sendable {
    // 1. Dedicated tick serializer lock (only step() acquires this)
    private let stepLock = NSLock()

    // 2. Leaf state lock protecting configuration, parameters, and cache
    private let stateLock = NSLock()

    // 3. Fast atomic running flag for zero-lock animation wakeup
    private let isRunningLock = NSLock()
    private var _isRunning: Bool = false
    public var isRunning: Bool {
        isRunningLock.lock()
        defer { isRunningLock.unlock() }
        return _isRunning
    }

    // --- Subsystems ---
    public let connectionID: Int32
    public let physicsEngine: HyprlandPhysicsEngine
    public let overviewEngine: OverviewLayoutEngine
    public let workspaceCoordinator: WorkspaceSwipeCoordinator
    public let ribbonCoordinator: RibbonSwipeCoordinator

    // --- DisplayLink Bridge State ---
    private var displayLinkPtr: UnsafeMutableRawPointer? = nil
    private var lastTimestamp: Double = 0.0

    // Callback on frame commit
    public var onFrameCommitted: (@Sendable ([UInt32: CGRect]) -> Void)?

    // --- Physical Window Sizes for Hardware Downscaling ---
    private var physicalSizes: [UInt32: CGSize] = [:]
    public var physicalSizeProvider: (@Sendable (UInt32) -> CGSize?)? = nil

    // --- Active Border State ---
    private var activeBorder: ActiveBorderTrackInfo? = nil
    public var activeBorderProvider: (@Sendable () -> ActiveBorderTrackInfo?)? = nil

    // --- Real Frame Provider (Desktop Resting Frames) ---
    public var realFrameProvider: (@Sendable (UInt32) -> CGRect?)? = nil

    // --- Active Windows Frames Provider (for gesture sliding when physics is at equilibrium) ---
    public var activeWindowsProvider: (@Sendable () -> [UInt32: CGRect])? = nil

    // --- Test & Telemetry Hooks ---
    public var onCommitBatch: (@Sendable (CompositorCommitRecord) -> Void)?
    public var onIdleSettled: (@Sendable () -> Void)?

    // --- Idle Control State ---
    public static let defaultIdleGracePeriod: Double = 0.250 // 250ms
    public var idleGracePeriod: Double = defaultIdleGracePeriod
    private var idleDuration: Double = 0.0

    /// Sets or updates the physical backing size of a window for hardware downscaling calculations.
    public func setPhysicalSize(wid: UInt32, size: CGSize) {
        stateLock.lock()
        defer { stateLock.unlock() }
        physicalSizes[wid] = size
    }

    /// Batch updates physical window sizes.
    public func updatePhysicalSizes(_ sizes: [UInt32: CGSize]) {
        stateLock.lock()
        defer { stateLock.unlock() }
        for (wid, sz) in sizes {
            physicalSizes[wid] = sz
        }
    }

    /// Retrieves the cached physical backing size of a window.
    public func physicalSize(for wid: UInt32) -> CGSize? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return physicalSizes[wid]
    }

    public func setActiveBorder(_ info: ActiveBorderTrackInfo?) {
        stateLock.lock()
        defer { stateLock.unlock() }
        self.activeBorder = info
    }

    public func clearActiveBorder() {
        stateLock.lock()
        defer { stateLock.unlock() }
        self.activeBorder = nil
    }

    public func currentActiveBorder() -> ActiveBorderTrackInfo? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return activeBorderProvider?() ?? activeBorder
    }

    public init(
        connectionID: Int32 = OmniBridge_GetConnectionID(),
        physicsEngine: HyprlandPhysicsEngine = HyprlandPhysicsEngine(),
        overviewEngine: OverviewLayoutEngine = OverviewLayoutEngine(),
        workspaceCoordinator: WorkspaceSwipeCoordinator = WorkspaceSwipeCoordinator(),
        ribbonCoordinator: RibbonSwipeCoordinator = RibbonSwipeCoordinator()
    ) {
        self.connectionID = connectionID
        self.physicsEngine = physicsEngine
        self.overviewEngine = overviewEngine
        self.workspaceCoordinator = workspaceCoordinator
        self.ribbonCoordinator = ribbonCoordinator

        self.physicsEngine.onAnimationStarted = { [weak self] in
            self?.requestAnimation()
        }
        self.ribbonCoordinator.onSwipeStarted = { [weak self] in
            self?.requestAnimation()
        }
    }

    deinit {
        stop()
    }

    // MARK: - DisplayLink Control

    /// Starts the hardware-synchronized display link (e.g. 120Hz ProMotion).
    public func start() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }

        if isRunning { return true }

        let callback: OmniDisplayLinkCallback = { userData, nowSec, _ in
            guard let ptr = userData else { return }
            let loop = Unmanaged<CompositorAnimationLoop>.fromOpaque(ptr).takeUnretainedValue()
            loop.handleDisplayLinkTick(nowSeconds: nowSec)
        }

        let context = Unmanaged.passUnretained(self).toOpaque()
        if displayLinkPtr == nil {
            displayLinkPtr = OmniBridge_CreateDisplayLink(callback, context)
        }

        guard let link = displayLinkPtr else { return false }

        if OmniBridge_StartDisplayLink(link) {
            isRunningLock.lock()
            _isRunning = true
            isRunningLock.unlock()
            lastTimestamp = CACurrentMediaTime()
            return true
        }
        return false
    }

    /// Stops the hardware display link.
    public func stop() {
        stateLock.lock()
        defer { stateLock.unlock() }

        guard isRunning, let link = displayLinkPtr else { return }
        OmniBridge_StopDisplayLink(link)
        OmniBridge_DestroyDisplayLink(link)
        displayLinkPtr = nil
        isRunningLock.lock()
        _isRunning = false
        isRunningLock.unlock()
    }

    @discardableResult
    public func startIfNeeded() -> Bool {
        if isRunning { return true }
        return start()
    }

    public func requestAnimation() {
        if isRunning { return }
        _ = startIfNeeded()
    }

    // MARK: - Frame Tick Logic

    private func handleDisplayLinkTick(nowSeconds: Double) {
        let dt: Double
        if lastTimestamp > 0.0 {
            dt = min(0.05, max(0.001, nowSeconds - lastTimestamp))
        } else {
            dt = 1.0 / 120.0
        }
        lastTimestamp = nowSeconds

        _ = step(dt: dt)

        let currentlyIdle = self.isIdle
        if currentlyIdle {
            idleDuration += dt
            if idleDuration >= idleGracePeriod {
                idleDuration = 0.0
                Task { [weak self] in
                    self?.stop()
                    self?.onIdleSettled?()
                }
            }
        } else {
            idleDuration = 0.0
        }
    }

    /// Advances all physical oscillators by dt seconds and atomically commits layout to WindowServer.
    /// Returns dictionary of all window bounds updated during this tick.
    public func step(dt: Double) -> [UInt32: CGRect] {
        // Ensure only one step executes at a time across concurrent threads
        stepLock.lock()
        defer { stepLock.unlock() }

        // Take fast snapshot of local mutable state (< 100ns under stateLock)
        let (cachedSizes, currentBorder, sizeProvider, frameProvider, borderProvider, winProvider, commitBatch, frameCommitted) = {
            stateLock.lock()
            defer { stateLock.unlock() }
            return (
                physicalSizes,
                activeBorder,
                physicalSizeProvider,
                realFrameProvider,
                activeBorderProvider,
                activeWindowsProvider,
                onCommitBatch,
                onFrameCommitted
            )
        }()

        var finalFrames: [UInt32: CGRect] = [:]

        // 1. Step Overview Layout Engine (Internal lock)
        let overviewResult = overviewEngine.step(dt: dt)
        let isOverviewActive = overviewEngine.isOverviewActive

        // 2. Step Workspace Swipe Coordinator (Internal lock)
        let workspaceResult = workspaceCoordinator.step(dt: dt)
        let workspaceOffset = workspaceResult.offset

        // Step Ribbon Swipe Coordinator (Internal lock)
        let ribbonResult = ribbonCoordinator.step(dt: dt)
        let ribbonOffset = ribbonResult.offset
        let isRibbonActive = ribbonCoordinator.state != .idle

        // 3. Step Hyprland Physics Engine (Internal lock; settle hooks dispatched)
        let physicsFrames = physicsEngine.step(dt: dt)

        if isOverviewActive {
            // Overview takes precedence: windows are positioned according to overview grid
            for (wid, rect) in overviewResult.frames {
                finalFrames[wid] = rect
            }
        } else if abs(workspaceOffset) > 0.1 {
            // Workspace sliding active: offset regular window frames horizontally
            let baseFrames = !physicsFrames.isEmpty ? physicsFrames : (winProvider?() ?? [:])
            for (wid, var rect) in baseFrames {
                rect.origin.x += CGFloat(workspaceOffset)
                finalFrames[wid] = rect
            }
        } else if isRibbonActive || abs(ribbonOffset) > 0.1 {
            // Ribbon sliding active: offset regular window frames horizontally
            let baseFrames = !physicsFrames.isEmpty ? physicsFrames : (winProvider?() ?? [:])
            for (wid, var rect) in baseFrames {
                rect.origin.x += CGFloat(ribbonOffset)
                finalFrames[wid] = rect
            }
        } else {
            // Standard desktop tiling physics
            finalFrames = physicsFrames
        }

        var recordedTransforms: [UInt32: CGAffineTransform] = [:]
        var recordedBorderTransform: (wid: UInt32, transform: CGAffineTransform)? = nil
        var recordedAlphas: [UInt32: Float] = [:]

        let borderInfo = borderProvider?() ?? currentBorder

        // 4. Atomic Compositor Commit via SLSTransaction with Lockstep Border (EXECUTED WITHOUT HOLDING stateLock!)
        if !finalFrames.isEmpty && connectionID > 0 {
            let conn = WindowServerConnection(connectionID: connectionID)

            _ = try? conn.withTransaction(synchronous: false) { txn in
                for (wid, visualRect) in finalFrames {
                    let realRect: CGRect
                    if isOverviewActive {
                        realRect = overviewEngine.closedFrame(for: wid) ?? visualRect
                    } else if let prov = frameProvider?(wid) {
                        realRect = prov
                    } else if let initial = physicsEngine.initialRect(for: wid) {
                        realRect = initial
                    } else if let target = physicsEngine.targetRect(for: wid) {
                        realRect = target
                    } else {
                        realRect = visualRect
                    }

                    let physSize = cachedSizes[wid] ?? sizeProvider?(wid) ?? realRect.size
                    txn.setVisualFrame(
                        wid: wid,
                        visual: visualRect,
                        real: realRect,
                        physicalSize: physSize,
                        semantics: .relativeToFrame
                    )
                    let tx = WindowVisualTransform(semantics: .relativeToFrame)
                        .visualTransform(visual: visualRect, real: realRect, physicalSize: physSize)
                    recordedTransforms[wid] = tx

                    if let alpha = physicsEngine.presentedAlpha(for: wid) {
                        txn.setAlpha(wid: wid, alpha: alpha)
                        recordedAlphas[wid] = alpha
                    }

                    let currentAlpha = physicsEngine.presentedAlpha(for: wid) ?? 1.0
                    Task { @MainActor in
                        HardwareSnapshotManager.shared.updateGhost(wid: wid, frame: visualRect, alpha: currentAlpha)
                    }
                }

                // Lockstep border batching in the same transaction
                if let border = borderInfo,
                   let targetVisualRect = finalFrames[border.targetWindowID] {
                    let resolved = BorderGeometry.resolve(
                        windowFrame: targetVisualRect,
                        rimWidth: border.rimWidth,
                        scale: border.backingScale
                    )
                    let borderVisualRect = resolved.surfaceFrame
                    txn.setVisualFrame(
                        wid: border.borderWindowID,
                        visual: borderVisualRect,
                        real: border.borderRealFrame,
                        physicalSize: border.borderRealFrame.size,
                        semantics: .relativeToFrame
                    )
                    let bTx = WindowVisualTransform(semantics: .relativeToFrame).visualTransform(
                        visual: borderVisualRect,
                        real: border.borderRealFrame,
                        physicalSize: border.borderRealFrame.size
                    )
                    recordedBorderTransform = (wid: border.borderWindowID, transform: bTx)
                }
            }
        } else if !finalFrames.isEmpty {
            // Emulated/test commit path (connectionID == 0)
            for (wid, visualRect) in finalFrames {
                let realRect: CGRect
                if isOverviewActive {
                    realRect = overviewEngine.closedFrame(for: wid) ?? visualRect
                } else if let prov = frameProvider?(wid) {
                    realRect = prov
                } else if let initial = physicsEngine.initialRect(for: wid) {
                    realRect = initial
                } else if let target = physicsEngine.targetRect(for: wid) {
                    realRect = target
                } else {
                    realRect = visualRect
                }
                let physSize = cachedSizes[wid] ?? sizeProvider?(wid) ?? realRect.size
                let tx = WindowVisualTransform(semantics: .relativeToFrame)
                    .visualTransform(visual: visualRect, real: realRect, physicalSize: physSize)
                recordedTransforms[wid] = tx

                if let alpha = physicsEngine.presentedAlpha(for: wid) {
                    recordedAlphas[wid] = alpha
                }

                let currentAlpha = physicsEngine.presentedAlpha(for: wid) ?? 1.0
                Task { @MainActor in
                    HardwareSnapshotManager.shared.updateGhost(wid: wid, frame: visualRect, alpha: currentAlpha)
                }
            }

            if let border = borderInfo,
               let targetVisualRect = finalFrames[border.targetWindowID] {
                let resolved = BorderGeometry.resolve(
                    windowFrame: targetVisualRect,
                    rimWidth: border.rimWidth,
                    scale: border.backingScale
                )
                let borderVisualRect = resolved.surfaceFrame
                let bTx = WindowVisualTransform(semantics: .relativeToFrame).visualTransform(
                    visual: borderVisualRect,
                    real: border.borderRealFrame,
                    physicalSize: border.borderRealFrame.size
                )
                recordedBorderTransform = (wid: border.borderWindowID, transform: bTx)
            }
        }

        if !finalFrames.isEmpty {
            let record = CompositorCommitRecord(
                windowTransforms: recordedTransforms,
                borderTransform: recordedBorderTransform,
                windowAlphas: recordedAlphas,
                presentedFrames: finalFrames
            )
            commitBatch?(record)
            frameCommitted?(finalFrames)
        }

        return finalFrames
    }

    /// Checks if all animation systems are currently at rest.
    public var isIdle: Bool {
        return !physicsEngine.hasActiveAnimations &&
               !overviewEngine.isOverviewActive &&
               abs(workspaceCoordinator.currentOffset) < 0.1 &&
               ribbonCoordinator.state == .idle &&
               abs(ribbonCoordinator.currentOffset) < 0.1
    }
}
