//
//  LayerShellManager.swift
//  OmniCore
//
//  Created for OmniBlack.
//  Shell Surfaces, Exclusive Struts & Layer Abstraction (Feature 41 / R7).
//

import Foundation
import CoreGraphics
import OmniBridge

/// Four-edge exclusive margins reserved by shell surfaces (status bars, docks, panels).
public struct ExclusiveStruts: Hashable, Codable, Sendable {
    public var top: CGFloat
    public var bottom: CGFloat
    public var left: CGFloat
    public var right: CGFloat

    public init(
        top: CGFloat = 0,
        bottom: CGFloat = 0,
        left: CGFloat = 0,
        right: CGFloat = 0
    ) {
        self.top = max(0, top)
        self.bottom = max(0, bottom)
        self.left = max(0, left)
        self.right = max(0, right)
    }

    /// Whether all strut edges are zero.
    public var isEmpty: Bool {
        top == 0 && bottom == 0 && left == 0 && right == 0
    }

    /// Applies the exclusive struts to an input rectangle (Quartz coordinates: top-left origin),
    /// clamping dimensions to a minimum safe size of 100x100.
    public func apply(to bounds: CGRect) -> CGRect {
        let x = bounds.origin.x + left
        let y = bounds.origin.y + top
        let w = max(100.0, bounds.width - (left + right))
        let h = max(100.0, bounds.height - (top + bottom))
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Merges another set of struts by taking the maximum per-side reservation.
    public func union(_ other: ExclusiveStruts) -> ExclusiveStruts {
        ExclusiveStruts(
            top: max(top, other.top),
            bottom: max(bottom, other.bottom),
            left: max(left, other.left),
            right: max(right, other.right)
        )
    }
}

/// Wayland layer-shell semantic tiers mapped to WindowServer system window levels.
public enum ShellLayer: String, Hashable, Codable, Sendable {
    case background
    case bottom
    case top
    case overlay

    /// Corresponding macOS WindowServer numeric level.
    public var windowLevel: Int32 {
        switch self {
        case .background:
            return -2147483603 // kCGDesktopWindowLevel
        case .bottom:
            return 0           // kCGBaseWindowLevel
        case .top:
            return 25          // kCGStatusWindowLevel
        case .overlay:
            return 102         // kCGOverlayWindowLevel
        }
    }
}

/// A declared layer-shell surface with associated struts and layer hierarchy.
public struct LayerSurface: Hashable, Sendable {
    public let surfaceID: UInt32
    public let layer: ShellLayer
    public var struts: ExclusiveStruts
    public let displayID: CGDirectDisplayID

    public init(
        surfaceID: UInt32,
        layer: ShellLayer,
        struts: ExclusiveStruts = ExclusiveStruts(),
        displayID: CGDirectDisplayID = 0
    ) {
        self.surfaceID = surfaceID
        self.layer = layer
        self.struts = struts
        self.displayID = displayID
    }
}

/// Manages desktop shell surfaces, multi-edge exclusive struts, and system-wide
/// reserved screen real estate publication via WindowServer MIG 30246 (SLSSetDockRectWithReason).
public final class LayerShellManager: @unchecked Sendable {
    public static let shared = LayerShellManager()

    private let lock = NSLock()
    private var surfaces: [UInt32: LayerSurface] = [:]
    private var displayManualStruts: [CGDirectDisplayID: ExclusiveStruts] = [:]

    public init() {}

    // MARK: - Surface Registration

    /// Registers or updates a layer-shell surface.
    public func registerSurface(_ surface: LayerSurface) {
        lock.lock()
        defer { lock.unlock() }
        surfaces[surface.surfaceID] = surface
    }

    /// Unregisters a surface by its identifier.
    @discardableResult
    public func unregisterSurface(surfaceID: UInt32) -> LayerSurface? {
        lock.lock()
        defer { lock.unlock() }
        return surfaces.removeValue(forKey: surfaceID)
    }

    /// Retrieves a surface if registered.
    public func surface(for surfaceID: UInt32) -> LayerSurface? {
        lock.lock()
        defer { lock.unlock() }
        return surfaces[surfaceID]
    }

    /// Returns all currently registered surfaces.
    public func allSurfaces() -> [LayerSurface] {
        lock.lock()
        defer { lock.unlock() }
        return Array(surfaces.values)
    }

    /// Sets manual / base struts for a display.
    public func setManualStruts(_ struts: ExclusiveStruts, for displayID: CGDirectDisplayID) {
        lock.lock()
        defer { lock.unlock() }
        displayManualStruts[displayID] = struts
    }

    /// Clears all registered surfaces and manual struts.
    public func removeAllSurfaces() {
        lock.lock()
        defer { lock.unlock() }
        surfaces.removeAll()
        displayManualStruts.removeAll()
    }

    // MARK: - Strut Aggregation & Usable Area

    /// Aggregates all active exclusive struts for a given display by taking the union of
    /// manual struts and all registered surfaces on that display.
    public func aggregateStruts(for displayID: CGDirectDisplayID) -> ExclusiveStruts {
        lock.lock()
        defer { lock.unlock() }

        var result = displayManualStruts[displayID] ?? ExclusiveStruts()
        for s in surfaces.values where s.displayID == displayID || s.displayID == 0 {
            result = result.union(s.struts)
        }
        return result
    }

    /// Computes the usable screen area for an arbitrary display rectangle given explicit struts.
    public static func usableArea(for displayBounds: CGRect, withStruts struts: ExclusiveStruts) -> CGRect {
        struts.apply(to: displayBounds)
    }

    /// Computes the usable screen area for a display by aggregating its active struts.
    public func usableArea(for displayBounds: CGRect, displayID: CGDirectDisplayID) -> CGRect {
        let struts = aggregateStruts(for: displayID)
        return Self.usableArea(for: displayBounds, withStruts: struts)
    }

    // MARK: - System Screen Area Publication (MIG 30246)

    /// Publishes reserved screen area to WindowServer via restricted SPI `SLSSetDockRectWithReason` (MIG 30246).
    /// This causes AppKit/WindowServer to update `NSScreen.visibleFrame` system-wide.
    @discardableResult
    public static func publishReservedScreenArea(
        displayBounds: CGRect,
        struts: ExclusiveStruts,
        cid: CGSConnectionID,
        reason: Int32 = 0
    ) -> CGError {
        guard cid > 0 else { return .illegalArgument }

        // Compute the primary reserved rectangle from the dominant strut edge
        let dockRect: CGRect
        if struts.top > 0 {
            dockRect = CGRect(x: displayBounds.origin.x, y: displayBounds.origin.y, width: displayBounds.width, height: struts.top)
        } else if struts.bottom > 0 {
            dockRect = CGRect(x: displayBounds.origin.x, y: displayBounds.maxY - struts.bottom, width: displayBounds.width, height: struts.bottom)
        } else if struts.left > 0 {
            dockRect = CGRect(x: displayBounds.origin.x, y: displayBounds.origin.y, width: struts.left, height: displayBounds.height)
        } else if struts.right > 0 {
            dockRect = CGRect(x: displayBounds.maxX - struts.right, y: displayBounds.origin.y, width: struts.right, height: displayBounds.height)
        } else {
            dockRect = .zero
        }

        return OmniBridge_SetDockRectWithReason(cid, dockRect, reason)
    }

    /// Publishes the aggregated reserved screen area for a given display to WindowServer.
    @discardableResult
    public func publishReservedScreenArea(
        displayBounds: CGRect,
        displayID: CGDirectDisplayID,
        cid: CGSConnectionID,
        reason: Int32 = 0
    ) -> CGError {
        let struts = aggregateStruts(for: displayID)
        return Self.publishReservedScreenArea(displayBounds: displayBounds, struts: struts, cid: cid, reason: reason)
    }
}
