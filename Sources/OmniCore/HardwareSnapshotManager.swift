import Foundation
import CoreGraphics
import AppKit
import QuartzCore
import OmniBridge

// =============================================================================
// MARK: - GhostSurfaceWindow
// =============================================================================

/// A lightweight, non-activating floating surface window hosting a hardware-captured
/// snapshot of a dying client application window to smoothly step exit animations
/// after client process termination without surface-teardown races or black flashes.
@MainActor
public final class GhostSurfaceWindow: NSPanel {

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public let originalWID: UInt32
    public let snapshotImage: CGImage?
    private let ghostLayer: CALayer

    public init(
        originalWID: UInt32,
        frame: CGRect,
        image: CGImage?,
        windowLevel: Int32 = Int32(CGWindowLevelKey.normalWindow.rawValue)
    ) {
        self.originalWID = originalWID
        self.snapshotImage = image
        self.ghostLayer = CALayer()

        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.ignoresMouseEvents = true
        self.level = NSWindow.Level(rawValue: Int(windowLevel))
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        self.ghostLayer.frame = CGRect(origin: .zero, size: frame.size)
        self.ghostLayer.contents = image
        self.ghostLayer.contentsGravity = .resize
        self.ghostLayer.masksToBounds = true
        view.layer = self.ghostLayer
        self.contentView = view

        self.orderFront(nil)
    }

    /// Updates the presented screen frame and opacity of this ghost window during exit physics stepping.
    public func updateVisualFrame(_ frame: CGRect, alpha: Float) {
        self.setFrame(frame, display: true)
        self.ghostLayer.frame = CGRect(origin: .zero, size: frame.size)
        self.alphaValue = CGFloat(max(0.0, min(1.0, alpha)))
    }

    /// Updates the affine transform and opacity of the hosted ghost surface layer.
    public func updateVisualTransform(_ transform: CGAffineTransform, alpha: Float) {
        self.ghostLayer.setAffineTransform(transform)
        self.alphaValue = CGFloat(max(0.0, min(1.0, alpha)))
    }

    /// Closes and dismantles this ghost surface window upon animation settle.
    public func dismiss() {
        self.orderOut(nil)
        self.close()
    }
}

// =============================================================================
// MARK: - HardwareSnapshotManager
// =============================================================================

/// Coordinates hardware display-pipeline window snapshotting, zero-copy texture caching,
/// live overview thumbnail generation, and transient ghost surface lifecycles.
public final class HardwareSnapshotManager: @unchecked Sendable {

    public static let shared = HardwareSnapshotManager()

    private let lock = NSLock()
    private var snapshotCache: [UInt32: CGImage] = [:]
    private var thumbnailCache: [UInt32: CGImage] = [:]

    @MainActor
    private var activeGhosts: [UInt32: GhostSurfaceWindow] = [:]

    public init() {}

    // MARK: - Hardware Window Capture

    /// Captures the visual contents of a window using private SkyLight display-pipeline SPIs.
    ///
    /// - Parameters:
    ///   - wid: The WindowServer window identifier.
    ///   - inRect: The sub-rectangle to capture in window coordinates, or `.zero` / `.null` for full bounds.
    ///   - options: SkyLight capture flags (passed to `SLSCaptureWindowsContentsToRectWithOptions`).
    /// - Returns: A hardware-composited `CGImageRef` directly referencing the display pipeline store, or `nil`.
    public func captureWindow(
        wid: UInt32,
        inRect: CGRect = .zero,
        options: UInt32 = 0
    ) -> CGImage? {
        guard wid > 0 else { return nil }

        let captureRect = (inRect.isNull || inRect.isEmpty) ? CGRect.null : inRect
        let cid = OmniBridge_GetConnectionID()

        if let unmanaged = OmniBridge_CaptureWindowContents(cid, wid, captureRect, options) {
            let image = unmanaged.takeRetainedValue()
            lock.lock()
            snapshotCache[wid] = image
            lock.unlock()
            return image
        }

        // Check if a previously cached snapshot is available
        lock.lock()
        defer { lock.unlock() }
        return snapshotCache[wid]
    }

    /// Generates or retrieves a live overview thumbnail for the given window ID.
    ///
    /// - Parameters:
    ///   - wid: The target window ID.
    ///   - inRect: Optional source window bounds.
    ///   - targetSize: The pixel dimensions for the thumbnail.
    /// - Returns: A scaled `CGImage` thumbnail suitable for Mission Control overview tiles.
    public func generateThumbnail(
        for wid: UInt32,
        inRect: CGRect = .zero,
        targetSize: CGSize = CGSize(width: 320, height: 180)
    ) -> CGImage? {
        lock.lock()
        if let cached = thumbnailCache[wid] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let fullImage = captureWindow(wid: wid, inRect: inRect) else {
            return nil
        }

        let width = max(1, Int(targetSize.width))
        let height = max(1, Int(targetSize.height))
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return fullImage
        }

        ctx.interpolationQuality = .high
        ctx.draw(fullImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let thumbnail = ctx.makeImage() ?? fullImage
        lock.lock()
        thumbnailCache[wid] = thumbnail
        lock.unlock()

        return thumbnail
    }

    /// Returns the cached snapshot for the given window ID without initiating a new capture.
    public func cachedSnapshot(for wid: UInt32) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        return snapshotCache[wid]
    }

    /// Returns the cached thumbnail for the given window ID without initiating a new capture.
    public func cachedThumbnail(for wid: UInt32) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        return thumbnailCache[wid]
    }

    /// Evicts cached snapshot and thumbnail representations for the specified window ID.
    public func evict(wid: UInt32) {
        lock.lock()
        snapshotCache.removeValue(forKey: wid)
        thumbnailCache.removeValue(forKey: wid)
        lock.unlock()
    }

    /// Purges all cached snapshot and thumbnail textures.
    public func clearCache() {
        lock.lock()
        snapshotCache.removeAll()
        thumbnailCache.removeAll()
        lock.unlock()
    }

    // MARK: - Ghost Window Management

    /// Spawns a `GhostSurfaceWindow` to smoothly step exit physics for an unmapping window.
    @MainActor
    public func createGhost(
        wid: UInt32,
        frame: CGRect,
        image: CGImage? = nil,
        level: Int32 = Int32(CGWindowLevelKey.normalWindow.rawValue)
    ) -> GhostSurfaceWindow {
        let snapshot = image ?? captureWindow(wid: wid, inRect: frame)
        let ghost = GhostSurfaceWindow(
            originalWID: wid,
            frame: frame,
            image: snapshot,
            windowLevel: level
        )
        activeGhosts[wid] = ghost
        return ghost
    }

    /// Updates the frame and opacity of an active ghost surface window.
    @MainActor
    public func updateGhost(wid: UInt32, frame: CGRect, alpha: Float) {
        activeGhosts[wid]?.updateVisualFrame(frame, alpha: alpha)
    }

    /// Destroys and cleans up the ghost surface window for the given window ID.
    @MainActor
    public func destroyGhost(for wid: UInt32) {
        if let ghost = activeGhosts.removeValue(forKey: wid) {
            ghost.dismiss()
        }
        evict(wid: wid)
    }

    /// Returns the active ghost surface window for the specified window ID, if one exists.
    @MainActor
    public func ghost(for wid: UInt32) -> GhostSurfaceWindow? {
        activeGhosts[wid]
    }
}
