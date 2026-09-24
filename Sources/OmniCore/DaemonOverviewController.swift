import Foundation
import CoreGraphics
import OmniBridge

// =============================================================================
// MARK: - DaemonOverviewController
// =============================================================================

/// Coordinates live Mission Control overview interactions via pure visual transforms
/// without mutating physical window boundaries or causing document reflow, and drives
/// live hardware-accelerated thumbnail generation without public CGWindowList capture.
public final class DaemonOverviewController: @unchecked Sendable {
    public let overviewEngine: OverviewLayoutEngine
    public let windowManager: LiveWindowManager?
    public let borderManager: AnyObject?
    public weak var compositorLoop: CompositorAnimationLoop?
    public let snapshotManager: HardwareSnapshotManager

    private let thumbnailLock = NSLock()
    private var thumbnails: [UInt32: CGImage] = [:]

    public init(
        overviewEngine: OverviewLayoutEngine,
        windowManager: LiveWindowManager?,
        borderManager: AnyObject? = nil,
        compositorLoop: CompositorAnimationLoop? = nil,
        snapshotManager: HardwareSnapshotManager = .shared
    ) {
        self.overviewEngine = overviewEngine
        self.windowManager = windowManager
        self.borderManager = borderManager
        self.compositorLoop = compositorLoop
        self.snapshotManager = snapshotManager
    }

    public func syncWindows() {
        if let wm = windowManager {
            wm.syncToOverview(engine: overviewEngine)
        }
        generateThumbnails()
    }

    /// Generates hardware-captured thumbnails for all windows currently registered in the overview grid.
    public func generateThumbnails(targetSize: CGSize = CGSize(width: 320, height: 180)) {
        let wids = overviewEngine.allWindowIDs()
        for wid in wids {
            let frame = overviewEngine.closedFrame(for: wid) ?? .zero
            if let thumb = snapshotManager.generateThumbnail(
                for: wid,
                inRect: frame,
                targetSize: targetSize
            ) {
                thumbnailLock.lock()
                thumbnails[wid] = thumb
                thumbnailLock.unlock()
            }
        }
    }

    /// Retrieves the cached hardware thumbnail for an overview window tile.
    public func thumbnail(for wid: UInt32) -> CGImage? {
        thumbnailLock.lock()
        if let thumb = thumbnails[wid] {
            thumbnailLock.unlock()
            return thumb
        }
        thumbnailLock.unlock()

        return snapshotManager.cachedThumbnail(for: wid)
    }

    public func toggle() {
        if !overviewEngine.isOverviewActive {
            syncWindows()
            overviewEngine.openOverview()
            compositorLoop?.startIfNeeded()
        } else {
            overviewEngine.closeOverview()
            compositorLoop?.startIfNeeded()
        }
    }

    public func dismiss() {
        overviewEngine.closeOverview()
        compositorLoop?.startIfNeeded()
    }

    public func confirmSelection() {
        let selectedWID = overviewEngine.selectedWindowID
        overviewEngine.closeOverview()
        compositorLoop?.startIfNeeded()
        if let wid = selectedWID {
            windowManager?.activateSelectedWindow(wid: wid)
        }
    }

    public func handleNavigation(direction: MoveDirection) {
        if let nextWID = overviewEngine.navigateSelection(direction: direction) {
            overviewEngine.setSelectedWindowID(nextWID)
        }
    }

    public func handleMouseDown(at location: CGPoint) -> Bool {
        guard overviewEngine.isOverviewActive else { return false }
        let selectedWID = overviewEngine.selectWindow(at: location)
        overviewEngine.closeOverview()
        compositorLoop?.startIfNeeded()
        if let wid = selectedWID {
            windowManager?.activateSelectedWindow(wid: wid)
        }
        return true
    }
}
