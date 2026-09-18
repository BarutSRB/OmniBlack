import AppKit
import QuartzCore
import OmniBridge
import OmniCore

// MARK: - HardwareBorderManager

/// Coordinates hardware border windows, binds movement groups, and tracks active window focus changes.
@MainActor
public final class HardwareBorderManager {

    public var isEnabled: Bool = true {
        didSet {
            if !isEnabled {
                removeAllBorders()
            }
        }
    }

    public let connectionID: Int32
    public var cornerRadius: CGFloat
    public var rimWidth: CGFloat
    public var focusedColor: CGColor
    public var unfocusedColor: CGColor

    /// When true (default), strictly ONE border overlay exists in WindowServer for the active focused window.
    /// Unfocused background windows have zero overlay surfaces, maximizing compositor performance.
    public var singleBorderOnly: Bool = true

    /// When true, OmniBlack automatically monitors macOS Accessibility display preference changes
    /// (AXShowBorders) and synchronizes border visibility / emphasis accordingly.
    public var followSystemAXShowBorders: Bool = false {
        didSet {
            if followSystemAXShowBorders {
                startMonitoringSystemAXBorders()
            } else {
                stopMonitoringSystemAXBorders()
            }
        }
    }

    /// The active border window assigned to the currently focused application window.
    public private(set) var activeBorderWindow: HardwareBorderWindow?

    /// Optional dictionary of borders maintained when tracking multiple windows simultaneously (legacy/multi-border mode).
    public private(set) var managedBorders: [UInt32: HardwareBorderWindow] = [:]

    /// The window ID of the window currently marked as focused.
    public private(set) var currentlyFocusedWindowID: UInt32 = 0

    /// Callback invoked when active focus shifts to a new window or app.
    public var onFocusChanged: ((_ windowID: UInt32, _ appName: String?, _ title: String?) -> Void)?

    private var appActivateObserver: NSObjectProtocol?
    private var axDisplayObserver: NSObjectProtocol?
    public private(set) var isTrackingFocus: Bool = false

    public init(
        connectionID: Int32 = WindowServerConnection.current.connectionID,
        cornerRadius: CGFloat = HardwareBorderView.defaultCornerRadius,
        rimWidth: CGFloat = HardwareBorderView.defaultRimWidth,
        focusedColor: CGColor = HardwareBorderView.defaultFocusedColor,
        unfocusedColor: CGColor = HardwareBorderView.defaultUnfocusedColor,
        singleBorderOnly: Bool = true,
        followSystemAXShowBorders: Bool = false
    ) {
        self.connectionID = connectionID
        self.cornerRadius = cornerRadius
        self.rimWidth = rimWidth
        self.focusedColor = focusedColor
        self.unfocusedColor = unfocusedColor
        self.singleBorderOnly = singleBorderOnly
        self.followSystemAXShowBorders = followSystemAXShowBorders

        if followSystemAXShowBorders {
            startMonitoringSystemAXBorders()
        }
    }

    isolated deinit {
        if let token = appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        if let token = axDisplayObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }

    // MARK: - Coordinate Conversions

    /// Converts CoreGraphics screen bounds (origin at top-left of primary display)
    /// to Cocoa screen coordinates (origin at bottom-left of primary display).
    public static func cgToCocoa(cgBounds: CGRect) -> CGRect {
        guard let primaryScreen = NSScreen.screens.first else { return cgBounds }
        let primaryHeight = primaryScreen.frame.height
        return CGRect(
            x: cgBounds.origin.x,
            y: primaryHeight - cgBounds.origin.y - cgBounds.size.height,
            width: cgBounds.size.width,
            height: cgBounds.size.height
        )
    }

    /// Converts Cocoa screen coordinates to CoreGraphics screen coordinates.
    public static func cocoaToCG(cocoaBounds: CGRect) -> CGRect {
        guard let primaryScreen = NSScreen.screens.first else { return cocoaBounds }
        let primaryHeight = primaryScreen.frame.height
        return CGRect(
            x: cocoaBounds.origin.x,
            y: primaryHeight - cocoaBounds.origin.y - cocoaBounds.size.height,
            width: cocoaBounds.size.width,
            height: cocoaBounds.size.height
        )
    }

    // MARK: - Focus Management

    /// Focuses the specified window ID and smoothly animates/repositions the active border.
    public func focusWindow(id: UInt32, frame: CGRect, animated: Bool = true) {
        guard isEnabled, id > 0 else { return }

        // Reuse or lazily create active border window
        let border: HardwareBorderWindow
        if let existing = activeBorderWindow {
            border = existing
        } else {
            let newBorder = HardwareBorderWindow(
                frame: frame,
                connectionID: connectionID,
                cornerRadius: cornerRadius,
                rimWidth: rimWidth,
                focusedColor: focusedColor,
                unfocusedColor: unfocusedColor
            )
            self.activeBorderWindow = newBorder
            border = newBorder
        }

        if currentlyFocusedWindowID == id {
            // Already focused, just refresh frame if changed
            border.updateFrame(frame, animated: animated)
            border.setFocusState(.focused, animated: animated)
        } else {
            if singleBorderOnly {
                // In single-border mode, guarantee no lingering background border windows exist
                if !managedBorders.isEmpty {
                    for (_, b) in managedBorders {
                        b.detach()
                        b.close()
                    }
                    managedBorders.removeAll()
                }
            } else {
                // If in legacy multi-border mode, demote previous window border to unfocused
                if currentlyFocusedWindowID > 0, let prevBorder = managedBorders[currentlyFocusedWindowID] {
                    prevBorder.setFocusState(.unfocused, animated: animated)
                }
            }

            currentlyFocusedWindowID = id
            border.attach(to: id, frame: frame, focusState: .focused, animated: animated)
        }
    }

    /// Convenience to focus a window given its CoreGraphics screen bounds.
    public func focusWindow(id: UInt32, cgBounds: CGRect, animated: Bool = true) {
        let cocoaFrame = Self.cgToCocoa(cgBounds: cgBounds)
        focusWindow(id: id, frame: cocoaFrame, animated: animated)
    }

    /// Updates the frame of a managed window border.
    public func updateWindowFrame(id: UInt32, frame: CGRect, animated: Bool = false) {
        if currentlyFocusedWindowID == id {
            activeBorderWindow?.updateFrame(frame, animated: animated)
        } else if let border = managedBorders[id] {
            border.updateFrame(frame, animated: animated)
        }
    }

    /// Unfocuses the specified window and hides the active border.
    public func unfocusWindow(id: UInt32) {
        if currentlyFocusedWindowID == id {
            activeBorderWindow?.detach()
            currentlyFocusedWindowID = 0
        }
        if let border = managedBorders[id] {
            border.setFocusState(.unfocused, animated: false)
        }
    }

    /// Unfocuses the currently active window border.
    public func unfocusActiveWindow() {
        if currentlyFocusedWindowID > 0 {
            unfocusWindow(id: currentlyFocusedWindowID)
        }
    }

    /// Refreshes the frame of the currently focused window querying live bounds from WindowServer.
    public func refreshFocusedWindowFrame() {
        guard isEnabled, currentlyFocusedWindowID > 0 else { return }
        var cgBounds = CGRect.zero
        let err = OmniBridge_GetWindowBounds(connectionID, currentlyFocusedWindowID, &cgBounds)
        if err == .success && cgBounds.width > 0 && cgBounds.height > 0 {
            let cocoaRect = Self.cgToCocoa(cgBounds: cgBounds)
            updateWindowFrame(id: currentlyFocusedWindowID, frame: cocoaRect, animated: false)
        }
    }

    /// Explicitly binds a separate persistent border for a window (for multi-border modes).
    public func setPersistentBorder(for id: UInt32, frame: CGRect, isFocused: Bool = false) {
        guard isEnabled, id > 0 else { return }
        self.singleBorderOnly = false

        let border = managedBorders[id] ?? HardwareBorderWindow(
            frame: frame,
            connectionID: connectionID,
            cornerRadius: cornerRadius,
            rimWidth: rimWidth,
            focusedColor: focusedColor,
            unfocusedColor: unfocusedColor
        )
        border.attach(to: id, frame: frame, focusState: isFocused ? .focused : .unfocused, animated: false)
        managedBorders[id] = border
    }

    /// Removes the border for the given window ID.
    public func removeBorder(for windowID: UInt32) {
        if currentlyFocusedWindowID == windowID {
            unfocusWindow(id: windowID)
        }
        if let border = managedBorders.removeValue(forKey: windowID) {
            border.detach()
            border.close()
        }
    }

    /// Removes and tears down all borders.
    public func removeAllBorders() {
        if let active = activeBorderWindow {
            active.detach()
            active.close()
            activeBorderWindow = nil
        }
        for (_, border) in managedBorders {
            border.detach()
            border.close()
        }
        managedBorders.removeAll()
        currentlyFocusedWindowID = 0
    }

    // MARK: - Dynamic Configuration & Theming

    /// Sets the focused window rim color.
    public func setFocusedColor(_ color: CGColor) {
        self.focusedColor = color
        activeBorderWindow?.borderView.focusedColor = color
        for (_, border) in managedBorders where border.focusState == .focused {
            border.borderView.focusedColor = color
        }
    }

    /// Sets the focused window rim color via hex string (e.g. "#33D17A" or "00FFCC").
    @discardableResult
    public func setFocusedColor(hex: String) -> Bool {
        guard let color = CGColor.parseHex(hex) else { return false }
        setFocusedColor(color)
        return true
    }

    /// Sets the rim thickness in points.
    public func setRimWidth(_ width: CGFloat) {
        let clamped = max(0.5, width)
        self.rimWidth = clamped
        activeBorderWindow?.borderView.rimWidth = clamped
        for (_, border) in managedBorders {
            border.borderView.rimWidth = clamped
        }
    }

    /// Sets the corner radius in points.
    public func setCornerRadius(_ radius: CGFloat) {
        let clamped = max(0.0, radius)
        self.cornerRadius = clamped
        activeBorderWindow?.borderView.cornerRadius = clamped
        for (_, border) in managedBorders {
            border.borderView.cornerRadius = clamped
        }
    }

    // MARK: - Native macOS AXShowBorders Integration

    /// Queries whether the macOS Accessibility "Show Borders" option is currently active in the OS.
    public static var isSystemAXShowBordersEnabled: Bool {
        CFPreferencesGetAppBooleanValue("AXShowBorders" as CFString, "com.apple.universalaccess" as CFString, nil)
    }

    /// Starts observing macOS accessibility display preference changes.
    public func startMonitoringSystemAXBorders() {
        guard axDisplayObserver == nil else { return }
        syncWithSystemAXBorders()

        axDisplayObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncWithSystemAXBorders()
            }
        }
    }

    /// Stops observing macOS accessibility display preference changes.
    public func stopMonitoringSystemAXBorders() {
        if let token = axDisplayObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
            axDisplayObserver = nil
        }
    }

    /// Synchronizes OmniBlack borders with the macOS system-wide AXShowBorders preference.
    public func syncWithSystemAXBorders() {
        let sysEnabled = Self.isSystemAXShowBordersEnabled
        if sysEnabled {
            // When user enabled macOS Show Borders, guarantee our hardware border is active
            self.isEnabled = true
        }
    }

    // MARK: - Automatic Focus Tracking

    /// Starts observing NSWorkspace active application changes.
    public func startTrackingFocus() {
        guard !isTrackingFocus else { return }
        isTrackingFocus = true

        appActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier
            Task { @MainActor [weak self] in
                self?.handleAppActivated(targetPID: pid)
            }
        }
    }

    /// Stops observing focus changes.
    public func stopTrackingFocus() {
        guard isTrackingFocus else { return }
        isTrackingFocus = false

        if let token = appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
            appActivateObserver = nil
        }
    }

    private func handleAppActivated(targetPID: pid_t?) {
        guard isEnabled else { return }
        let pid = targetPID ?? NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        guard pid > 0 else { return }

        var foundWindow = false
        let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []

        for info in windowList {
            if let windowPID = info[kCGWindowOwnerPID as String] as? pid_t, windowPID == pid,
               let wid = info[kCGWindowNumber as String] as? UInt32,
               let layer = info[kCGWindowLayer as String] as? Int32, layer == 0,
               let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
               let cgRect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) {
                let cocoaRect = Self.cgToCocoa(cgBounds: cgRect)
                focusWindow(id: wid, frame: cocoaRect, animated: true)

                let appName = info[kCGWindowOwnerName as String] as? String ?? NSWorkspace.shared.frontmostApplication?.localizedName
                let windowTitle = info[kCGWindowName as String] as? String
                onFocusChanged?(wid, appName, windowTitle)
                foundWindow = true
                break
            }
        }

        if !foundWindow {
            unfocusActiveWindow()
            onFocusChanged?(0, NSWorkspace.shared.frontmostApplication?.localizedName, nil)
        }
    }
}
