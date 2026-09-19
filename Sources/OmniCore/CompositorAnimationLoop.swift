import Foundation
import CoreGraphics
import QuartzCore
import OmniBridge

// =============================================================================
// MARK: - CompositorAnimationLoop
// =============================================================================

/// Coordinates 120Hz / VBlank display-synchronized animation ticks across
/// HyprlandPhysicsEngine, OverviewLayoutEngine, and WorkspaceSwipeCoordinator,
/// atomically committing window transformations to WindowServer via SLSTransaction.
public final class CompositorAnimationLoop: @unchecked Sendable {
    private let lock = NSLock()

    // --- Subsystems ---
    public let connectionID: Int32
    public let physicsEngine: HyprlandPhysicsEngine
    public let overviewEngine: OverviewLayoutEngine
    public let workspaceCoordinator: WorkspaceSwipeCoordinator

    // --- DisplayLink Bridge State ---
    private var displayLinkPtr: UnsafeMutableRawPointer? = nil
    public private(set) var isRunning: Bool = false
    private var lastTimestamp: Double = 0.0

    // Callback on frame commit
    public var onFrameCommitted: (@Sendable ([UInt32: CGRect]) -> Void)?

    // --- Physical Window Sizes for Hardware Downscaling ---
    private var physicalSizes: [UInt32: CGSize] = [:]
    public var physicalSizeProvider: (@Sendable (UInt32) -> CGSize?)? = nil

    /// Sets or updates the physical backing size of a window for hardware downscaling calculations.
    public func setPhysicalSize(wid: UInt32, size: CGSize) {
        lock.lock()
        defer { lock.unlock() }
        physicalSizes[wid] = size
    }

    /// Batch updates physical window sizes.
    public func updatePhysicalSizes(_ sizes: [UInt32: CGSize]) {
        lock.lock()
        defer { lock.unlock() }
        for (wid, sz) in sizes {
            physicalSizes[wid] = sz
        }
    }

    /// Retrieves the cached physical backing size of a window.
    public func physicalSize(for wid: UInt32) -> CGSize? {
        lock.lock()
        defer { lock.unlock() }
        return physicalSizes[wid]
    }

    public init(
        connectionID: Int32 = OmniBridge_GetConnectionID(),
        physicsEngine: HyprlandPhysicsEngine = HyprlandPhysicsEngine(),
        overviewEngine: OverviewLayoutEngine = OverviewLayoutEngine(),
        workspaceCoordinator: WorkspaceSwipeCoordinator = WorkspaceSwipeCoordinator()
    ) {
        self.connectionID = connectionID
        self.physicsEngine = physicsEngine
        self.overviewEngine = overviewEngine
        self.workspaceCoordinator = workspaceCoordinator
    }

    deinit {
        stop()
    }

    // MARK: - DisplayLink Control

    /// Starts the hardware-synchronized display link (e.g. 120Hz ProMotion).
    public func start() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard !isRunning else { return true }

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
            isRunning = true
            lastTimestamp = CACurrentMediaTime()
            return true
        }
        return false
    }

    /// Stops the hardware display link.
    public func stop() {
        lock.lock()
        defer { lock.unlock() }

        guard isRunning, let link = displayLinkPtr else { return }
        OmniBridge_StopDisplayLink(link)
        OmniBridge_DestroyDisplayLink(link)
        displayLinkPtr = nil
        isRunning = false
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
    }

    /// Advances all physical oscillators by dt seconds and atomically commits layout to WindowServer.
    /// Returns dictionary of all window bounds updated during this tick.
    public func step(dt: Double) -> [UInt32: CGRect] {
        lock.lock()
        defer { lock.unlock() }

        var finalFrames: [UInt32: CGRect] = [:]

        // 1. Step Overview Layout Engine
        let overviewResult = overviewEngine.step(dt: dt)
        let isOverviewActive = overviewEngine.isOverviewActive

        // 2. Step Workspace Swipe Coordinator
        let workspaceResult = workspaceCoordinator.step(dt: dt)
        let workspaceOffset = workspaceResult.offset

        // 3. Step Hyprland Physics Engine
        let physicsFrames = physicsEngine.step(dt: dt)

        if isOverviewActive {
            // Overview takes precedence: windows are positioned according to overview grid
            for (wid, rect) in overviewResult.frames {
                finalFrames[wid] = rect
            }
        } else if abs(workspaceOffset) > 0.1 {
            // Workspace sliding active: offset regular window frames horizontally
            for (wid, var rect) in physicsFrames {
                rect.origin.x += CGFloat(workspaceOffset)
                finalFrames[wid] = rect
            }
        } else {
            // Standard desktop tiling physics
            finalFrames = physicsFrames
        }

        // 4. Atomic Compositor Commit via SLSTransaction with Hardware Downscaling
        if !finalFrames.isEmpty && connectionID > 0 {
            let conn = WindowServerConnection(connectionID: connectionID)
            let cachedSizes = physicalSizes
            let provider = physicalSizeProvider
            _ = try? conn.withTransaction { txn in
                for (wid, rect) in finalFrames {
                    let physSize = cachedSizes[wid] ?? provider?(wid)
                    txn.setTile(wid: wid, targetBounds: rect, physicalSize: physSize)
                }
            }
        }

        if !finalFrames.isEmpty {
            onFrameCommitted?(finalFrames)
        }

        return finalFrames
    }

    /// Checks if all animation systems are currently at rest.
    public var isIdle: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !physicsEngine.hasActiveAnimations &&
               !overviewEngine.isOverviewActive &&
               abs(workspaceCoordinator.currentOffset) < 0.1
    }
}
