import Foundation
import CoreGraphics
#if canImport(AppKit)
import AppKit
#endif

// =============================================================================
// MARK: - SpecialWorkspaceTransition
// =============================================================================

/// Describes the state transition result when toggling or moving a special workspace.
public struct SpecialWorkspaceTransition: Sendable, Equatable {
    public enum Action: Sendable, Equatable {
        case open(name: String, windowIDs: [WindowID], displayID: CGDirectDisplayID)
        case close(name: String, windowIDs: [WindowID], displayID: CGDirectDisplayID)
        case migrate(name: String, windowIDs: [WindowID], from: CGDirectDisplayID, to: CGDirectDisplayID)
        case noOp
    }

    public let action: Action
    public let windowToFocus: WindowID?

    public init(action: Action, windowToFocus: WindowID? = nil) {
        self.action = action
        self.windowToFocus = windowToFocus
    }
}

// =============================================================================
// MARK: - SpecialWorkspaceBackdrop
// =============================================================================

#if canImport(AppKit)
/// Level 2 backdrop dimming panel for special workspaces.
@MainActor
public final class SpecialWorkspaceBackdropPanel: NSPanel {
    public init(frame: NSRect, dimAlpha: CGFloat = 0.4) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isOpaque = false
        self.backgroundColor = NSColor.black.withAlphaComponent(dimAlpha)
        // Level 2 sits immediately below floating windows (level 3)
        self.level = NSWindow.Level(2)
        self.ignoresMouseEvents = false
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        self.hasShadow = false
    }

    public override var canBecomeKey: Bool {
        return false
    }

    public override var canBecomeMain: Bool {
        return false
    }
}
#endif

// =============================================================================
// MARK: - SpecialWorkspaceManager
// =============================================================================

/// Thread-safe manager for Hyprland-style named scratchpads / special workspaces.
/// Coordinates window membership, display-level stacking at `kCGFloatingWindowLevel` (3),
/// multi-monitor display migration, focus restoration, and autoclose on empty.
public final class SpecialWorkspaceManager: @unchecked Sendable {
    private let lock = NSLock()

    /// Map of active special workspace name per display ID.
    private var activeSpecialOnDisplay: [CGDirectDisplayID: String] = [:]

    /// Windows contained in each special workspace, keyed by normalized name (e.g. `special:term`).
    private var specialWindows: [String: Set<WindowID>] = [:]

    /// Tracks the most recently focused window within each special workspace.
    private var windowLastFocused: [String: WindowID] = [:]

    /// Tracks the normal window that was focused before a special workspace was opened on a display.
    private var previousFocusedNormalWindow: [CGDirectDisplayID: WindowID] = [:]

    /// Floating level assigned to scratchpad windows in WindowServer (level 3).
    public static let floatingWindowLevel: Int32 = 3

    /// Dimming backdrop level in WindowServer (level 2).
    public static let backdropWindowLevel: Int32 = 2

    public init() {}

    // MARK: - Normalization Helper

    public static func normalizeName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("special:") {
            return trimmed
        }
        return "special:\(trimmed)"
    }

    // MARK: - Queries

    public func activeSpecialWorkspace(for displayID: CGDirectDisplayID) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return activeSpecialOnDisplay[displayID]
    }

    public func allActiveSpecialWorkspaces() -> [CGDirectDisplayID: String] {
        lock.lock()
        defer { lock.unlock() }
        return activeSpecialOnDisplay
    }

    public func isWindowInSpecialWorkspace(_ wid: WindowID) -> String? {
        lock.lock()
        defer { lock.unlock() }
        for (name, set) in specialWindows where set.contains(wid) {
            return name
        }
        return nil
    }

    public func windowsInSpecialWorkspace(_ name: String) -> [WindowID] {
        lock.lock()
        defer { lock.unlock() }
        let normalized = Self.normalizeName(name)
        return Array(specialWindows[normalized] ?? [])
    }

    public func allSpecialWorkspaces() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(specialWindows.keys).sorted()
    }

    public func displayHostingSpecial(_ name: String) -> CGDirectDisplayID? {
        lock.lock()
        defer { lock.unlock() }
        let normalized = Self.normalizeName(name)
        for (d, n) in activeSpecialOnDisplay where n == normalized {
            return d
        }
        return nil
    }

    public func lastFocusedWindow(inSpecial name: String) -> WindowID? {
        lock.lock()
        defer { lock.unlock() }
        let normalized = Self.normalizeName(name)
        return windowLastFocused[normalized]
    }

    public func previousNormalWindow(on displayID: CGDirectDisplayID) -> WindowID? {
        lock.lock()
        defer { lock.unlock() }
        return previousFocusedNormalWindow[displayID]
    }

    @discardableResult
    public func clearPreviousNormalWindow(on displayID: CGDirectDisplayID) -> WindowID? {
        lock.lock()
        defer { lock.unlock() }
        return previousFocusedNormalWindow.removeValue(forKey: displayID)
    }

    public func handleDisplayDisconnected(_ displayID: CGDirectDisplayID) {
        lock.lock()
        defer { lock.unlock() }
        activeSpecialOnDisplay.removeValue(forKey: displayID)
        previousFocusedNormalWindow.removeValue(forKey: displayID)
    }

    // MARK: - Window Membership & Focus Tracking

    public func addWindow(_ wid: WindowID, toSpecial name: String) {
        lock.lock()
        defer { lock.unlock() }
        let normalized = Self.normalizeName(name)

        // Remove from any other special workspace first
        for (otherName, var set) in specialWindows where otherName != normalized && set.contains(wid) {
            set.remove(wid)
            specialWindows[otherName] = set
        }

        specialWindows[normalized, default: []].insert(wid)
        windowLastFocused[normalized] = wid
    }

    @discardableResult
    public func removeWindow(_ wid: WindowID) -> (specialName: String, shouldClose: Bool)? {
        lock.lock()
        defer { lock.unlock() }

        for (displayID, prevWID) in previousFocusedNormalWindow where prevWID == wid {
            previousFocusedNormalWindow.removeValue(forKey: displayID)
        }

        for (name, var set) in specialWindows where set.contains(wid) {
            set.remove(wid)
            specialWindows[name] = set
            if windowLastFocused[name] == wid {
                windowLastFocused[name] = set.first
            }

            let shouldClose = set.isEmpty
            if shouldClose {
                // Autoclose on empty
                for (displayID, activeName) in activeSpecialOnDisplay where activeName == name {
                    activeSpecialOnDisplay.removeValue(forKey: displayID)
                }
            }
            return (name, shouldClose)
        }
        return nil
    }

    public func setWindowLastFocused(_ wid: WindowID, inSpecial name: String) {
        lock.lock()
        defer { lock.unlock() }
        let normalized = Self.normalizeName(name)
        if specialWindows[normalized]?.contains(wid) == true {
            windowLastFocused[normalized] = wid
        }
    }

    // MARK: - State Machine Toggle

    /// Toggles a named special workspace on the specified display.
    /// Returns the transition action and window to focus.
    public func toggleSpecialWorkspace(
        name: String,
        on displayID: CGDirectDisplayID,
        currentlyFocused: WindowID?
    ) -> SpecialWorkspaceTransition {
        lock.lock()
        defer { lock.unlock() }

        let normalized = Self.normalizeName(name)

        // CASE 1: Already active on this display -> HIDE
        if activeSpecialOnDisplay[displayID] == normalized {
            activeSpecialOnDisplay.removeValue(forKey: displayID)
            let wids = Array(specialWindows[normalized] ?? [])
            let restoreFocus = previousFocusedNormalWindow.removeValue(forKey: displayID)
            return SpecialWorkspaceTransition(
                action: .close(name: normalized, windowIDs: wids, displayID: displayID),
                windowToFocus: restoreFocus
            )
        }

        // CASE 2: Active on another remote display -> MIGRATE to current display
        for (remoteDisplay, openName) in activeSpecialOnDisplay where openName == normalized {
            activeSpecialOnDisplay.removeValue(forKey: remoteDisplay)
            activeSpecialOnDisplay[displayID] = normalized

            if let focused = currentlyFocused {
                previousFocusedNormalWindow[displayID] = focused
            }

            let wids = Array(specialWindows[normalized] ?? [])
            let targetFocus = windowLastFocused[normalized] ?? wids.first
            return SpecialWorkspaceTransition(
                action: .migrate(name: normalized, windowIDs: wids, from: remoteDisplay, to: displayID),
                windowToFocus: targetFocus
            )
        }

        // CASE 3: Closed globally -> OPEN on current display
        activeSpecialOnDisplay[displayID] = normalized
        if let focused = currentlyFocused {
            previousFocusedNormalWindow[displayID] = focused
        }
        let wids = Array(specialWindows[normalized] ?? [])
        let targetFocus = windowLastFocused[normalized] ?? wids.first
        return SpecialWorkspaceTransition(
            action: .open(name: normalized, windowIDs: wids, displayID: displayID),
            windowToFocus: targetFocus
        )
    }

    /// Moves a window to a special workspace, optionally closing it if silent.
    /// Returns whether the destination special workspace is currently active on the specified display (or any display if displayID is nil).
    @discardableResult
    public func moveToSpecialWorkspace(
        windowID: WindowID,
        toSpecial name: String,
        on displayID: CGDirectDisplayID? = nil,
        silent: Bool = false
    ) -> Bool {
        addWindow(windowID, toSpecial: name)
        let normalized = Self.normalizeName(name)
        if let d = displayID {
            return activeSpecialWorkspace(for: d) == normalized
        } else {
            return displayHostingSpecial(normalized) != nil
        }
    }

    // MARK: - Multi-Monitor Migration Math

    /// Translates window frames during display migration, with out-of-bounds recentering.
    public static func migrateRect(
        rect: CGRect,
        from sourceDisplayBounds: CGRect,
        to targetDisplayBounds: CGRect
    ) -> CGRect {
        let deltaX = targetDisplayBounds.origin.x - sourceDisplayBounds.origin.x
        let deltaY = targetDisplayBounds.origin.y - sourceDisplayBounds.origin.y

        var newRect = CGRect(
            x: rect.origin.x + deltaX,
            y: rect.origin.y + deltaY,
            width: min(rect.width, targetDisplayBounds.width),
            height: min(rect.height, targetDisplayBounds.height)
        )

        // If window center point falls outside target display, re-center within target display
        let mid = CGPoint(x: newRect.midX, y: newRect.midY)
        if !targetDisplayBounds.contains(mid) {
            let cx = targetDisplayBounds.origin.x + (targetDisplayBounds.width - newRect.width) / 2.0
            let cy = targetDisplayBounds.origin.y + (targetDisplayBounds.height - newRect.height) / 2.0
            newRect.origin = CGPoint(x: cx, y: cy)
        }

        return newRect
    }
}
