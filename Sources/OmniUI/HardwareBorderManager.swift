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
    public var cornerRadius: CGFloat {
        didSet {
            let clamped = max(0.0, cornerRadius)
            if cornerRadius != clamped {
                cornerRadius = clamped
            }
            activeBorderWindow?.borderView.cornerRadius = cornerRadius
        }
    }

    public var rimWidth: CGFloat {
        didSet {
            let clamped = max(0.5, rimWidth)
            if rimWidth != clamped {
                rimWidth = clamped
            }
            activeBorderWindow?.borderView.rimWidth = rimWidth
        }
    }

    public var borderWidth: CGFloat {
        get { rimWidth }
        set { rimWidth = newValue }
    }

    public var focusedColor: CGColor {
        didSet {
            activeBorderWindow?.borderView.focusedColor = focusedColor
        }
    }

    public var activeColor: CGColor {
        get { focusedColor }
        set { focusedColor = newValue }
    }

    public var unfocusedColor: CGColor {
        didSet {
            activeBorderWindow?.borderView.unfocusedColor = unfocusedColor
        }
    }

    /// Default ordering of the border relative to the target window (.below or .above).
    public var orderMode: WindowOrderMode = .below

    /// Strictly ONE border overlay exists in WindowServer exclusively for the active focused window.
    /// Unfocused background windows have strictly ZERO overlay surfaces, maximizing compositor performance.
    public let singleBorderOnly: Bool = true

    /// Tracks whether the active focused window is currently in fullscreen mode (native space or layout zoom).
    public private(set) var isCurrentlyFullscreen: Bool = false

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

    /// The window ID of the window currently marked as focused (nil if no window is focused).
    public private(set) var currentlyFocusedWindowID: UInt32? = nil

    /// Callback invoked when active focus shifts to a new window or app.
    public var onFocusChanged: ((_ windowID: UInt32, _ appName: String?, _ title: String?) -> Void)?

    private var axDisplayObserver: NSObjectProtocol?
    public private(set) var isTrackingFocus: Bool = false

    public init(
        connectionID: Int32 = WindowServerConnection.current.connectionID,
        cornerRadius: CGFloat = HardwareBorderView.defaultCornerRadius,
        rimWidth: CGFloat = HardwareBorderView.defaultRimWidth,
        borderWidth: CGFloat? = nil,
        focusedColor: CGColor = HardwareBorderView.defaultFocusedColor,
        activeColor: CGColor? = nil,
        unfocusedColor: CGColor = HardwareBorderView.defaultUnfocusedColor,
        singleBorderOnly: Bool = true,
        followSystemAXShowBorders: Bool = false
    ) {
        self.connectionID = connectionID
        self.cornerRadius = max(0.0, cornerRadius)
        self.rimWidth = max(0.5, borderWidth ?? rimWidth)
        self.focusedColor = activeColor ?? focusedColor
        self.unfocusedColor = unfocusedColor
        self.followSystemAXShowBorders = followSystemAXShowBorders

        if followSystemAXShowBorders {
            startMonitoringSystemAXBorders()
        }
    }

    isolated deinit {
        if let token = axDisplayObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }

    // MARK: - Screen & Coordinate Conversions

    /// Calculates the backing scale factor from the NSScreen containing the center of the window frame.
    public static func backingScale(for frame: CGRect) -> CGFloat {
        HardwareBorderWindow.backingScale(for: frame)
    }

    /// Convenience to calculate backing scale factor from CoreGraphics screen bounds.
    public static func backingScale(forCGBounds cgBounds: CGRect) -> CGFloat {
        let cocoaFrame = cgToCocoa(cgBounds: cgBounds)
        return backingScale(for: cocoaFrame)
    }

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

    /// Checks if the connection's active space is a native fullscreen space (type == 2).
    public static func isCurrentSpaceFullscreen(connectionID: Int32) -> Bool {
        guard connectionID > 0 else { return false }
        if let unmanagedSpaces = OmniBridge_CopyManagedDisplaySpaces(connectionID) {
            let cfSpaces = unmanagedSpaces.takeRetainedValue()
            if let displayDicts = cfSpaces as? [[String: Any]] {
                for disp in displayDicts {
                    if let currentDict = disp["Current Space"] as? [String: Any],
                       let sid = SpaceManager.extractSpaceID(from: currentDict["id64"]),
                       let spaces = disp["Spaces"] as? [[String: Any]] {
                        for s in spaces {
                            if let sID = SpaceManager.extractSpaceID(from: s["id64"]), sID == sid {
                                let rawType = (s["type"] as? NSNumber)?.intValue ?? (s["type"] as? Int) ?? 0
                                if rawType == SpaceType.fullscreen.rawValue {
                                    return true
                                }
                            }
                        }
                    }
                }
            }
        }
        return false
    }

    // MARK: - Focus Management

    /// Binds the border manager exclusively to a LiveWindowManager instance,
    /// synchronizing border focus and fullscreen state automatically.
    public func bind(to windowManager: LiveWindowManager) {
        windowManager.onFocusChanged = { [weak self] wid, appName, title in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if wid != 0 {
                    self.focusWindow(
                        id: wid,
                        isFullscreen: false,
                        animated: true
                    )
                } else {
                    self.unfocusActiveWindow()
                }
                self.onFocusChanged?(wid, appName, title)
            }
        }
    }

    /// Focuses the specified window ID and smoothly animates/repositions the active border.
    /// If `id` is 0 or `nil`, or if `isEnabled` is false, or if bounds cannot be retrieved,
    /// active window focus is lost and the border is detached and ordered out.
    /// If `isFullscreen` is true or if the space is a native fullscreen space, the border is hidden.
    public func focusWindow(
        id: UInt32?,
        frame: CGRect? = nil,
        isFullscreen: Bool = false,
        animated: Bool = true
    ) {
        guard isEnabled, let wid = id, wid > 0 else {
            unfocusActiveWindow()
            return
        }

        let isNative = Self.isCurrentSpaceFullscreen(connectionID: connectionID)
        let shouldHide = isFullscreen || isNative
        self.isCurrentlyFullscreen = shouldHide
        self.currentlyFocusedWindowID = wid

        if shouldHide {
            activeBorderWindow?.orderOut(nil)
            return
        }

        let targetFrame: CGRect
        if let explicitFrame = frame, explicitFrame.width > 0, explicitFrame.height > 0 {
            targetFrame = explicitFrame
        } else {
            var cgBounds = CGRect.zero
            let err = OmniBridge_GetWindowBounds(connectionID, wid, &cgBounds)
            guard err == .success, cgBounds.width > 0, cgBounds.height > 0 else {
                unfocusActiveWindow()
                return
            }
            targetFrame = Self.cgToCocoa(cgBounds: cgBounds)
        }

        let scale = Self.backingScale(for: targetFrame)

        // Reuse or lazily create active border window
        let border: HardwareBorderWindow
        if let existing = activeBorderWindow {
            border = existing
        } else {
            let newBorder = HardwareBorderWindow(
                frame: targetFrame,
                connectionID: connectionID,
                cornerRadius: cornerRadius,
                rimWidth: rimWidth,
                focusedColor: focusedColor,
                unfocusedColor: unfocusedColor
            )
            self.activeBorderWindow = newBorder
            border = newBorder
        }

        if border.targetWindowID == wid && border.isAttached {
            border.updateFrame(targetFrame, backingScale: scale, animated: animated)
            border.setFocusState(.focused, animated: animated)
        } else {
            border.attach(to: wid, frame: targetFrame, backingScale: scale, focusState: .focused, animated: animated, orderMode: orderMode)
        }
    }

    /// Convenience to focus a window given its CoreGraphics screen bounds.
    public func focusWindow(id: UInt32?, cgBounds: CGRect, isFullscreen: Bool = false, animated: Bool = true) {
        let cocoaFrame = Self.cgToCocoa(cgBounds: cgBounds)
        focusWindow(id: id, frame: cocoaFrame, isFullscreen: isFullscreen, animated: animated)
    }

    /// Sets the fullscreen suppression state for a target window.
    public func setFullscreen(id: UInt32, isFullscreen: Bool) {
        guard currentlyFocusedWindowID == id else { return }
        self.isCurrentlyFullscreen = isFullscreen
        if isFullscreen {
            activeBorderWindow?.orderOut(nil)
        } else {
            refreshFocusedWindowFrame()
        }
    }

    /// Updates the frame of the active window border.
    public func updateWindowFrame(id: UInt32, frame: CGRect, animated: Bool = false) {
        if currentlyFocusedWindowID == id {
            let scale = Self.backingScale(for: frame)
            activeBorderWindow?.updateFrame(frame, backingScale: scale, animated: animated)
        }
    }

    /// Unfocuses the specified window and hides the active border.
    public func unfocusWindow(id: UInt32) {
        if currentlyFocusedWindowID == id {
            unfocusActiveWindow()
        }
    }

    /// Unfocuses the currently active window border and orders it out.
    public func unfocusActiveWindow() {
        activeBorderWindow?.detach()
        activeBorderWindow?.orderOut(nil)
        currentlyFocusedWindowID = nil
        isCurrentlyFullscreen = false
    }

    /// Refreshes the frame of the currently focused window querying live bounds from WindowServer.
    public func refreshFocusedWindowFrame() {
        guard isEnabled, let focusedID = currentlyFocusedWindowID, focusedID > 0 else { return }
        if isCurrentlyFullscreen { return }
        var cgBounds = CGRect.zero
        let err = OmniBridge_GetWindowBounds(connectionID, focusedID, &cgBounds)
        if err == .success && cgBounds.width > 0 && cgBounds.height > 0 {
            let cocoaRect = Self.cgToCocoa(cgBounds: cgBounds)
            updateWindowFrame(id: focusedID, frame: cocoaRect, animated: false)
        }
    }

    /// Removes the border for the given window ID.
    public func removeBorder(for windowID: UInt32) {
        if currentlyFocusedWindowID == windowID {
            unfocusActiveWindow()
        }
    }

    /// Removes and tears down all borders.
    public func removeAllBorders() {
        if let active = activeBorderWindow {
            active.detach()
            active.orderOut(nil)
            active.close()
            activeBorderWindow = nil
        }
        currentlyFocusedWindowID = nil
        isCurrentlyFullscreen = false
    }

    // MARK: - Dynamic Configuration & Theming

    /// Triggers a smooth color fade transition on the active border.
    public func animateColorFade(duration: CFTimeInterval = 0.15) {
        activeBorderWindow?.borderView.applyStyles(animated: true)
    }

    /// Sets the focused window rim color with optional animated transition.
    public func setFocusedColor(_ color: CGColor, animated: Bool = true) {
        self.focusedColor = color
        activeBorderWindow?.borderView.focusedColor = color
        if animated {
            activeBorderWindow?.borderView.applyStyles(animated: true)
        }
    }

    /// Sets the unfocused window rim color with optional animated transition.
    public func setUnfocusedColor(_ color: CGColor, animated: Bool = true) {
        self.unfocusedColor = color
        activeBorderWindow?.borderView.unfocusedColor = color
        if animated {
            activeBorderWindow?.borderView.applyStyles(animated: true)
        }
    }

    /// Sets the focused window rim color via hex string (e.g. "#33D17A" or "00FFCC").
    @discardableResult
    public func setFocusedColor(hex: String) -> Bool {
        guard let color = CGColor.parseHex(hex) else { return false }
        setFocusedColor(color, animated: true)
        return true
    }

    /// Sets the rim thickness in points.
    public func setRimWidth(_ width: CGFloat) {
        self.rimWidth = width
    }

    /// Sets the corner radius in points.
    public func setCornerRadius(_ radius: CGFloat) {
        self.cornerRadius = radius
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
            self.isEnabled = true
        }
    }

    // MARK: - Automatic Focus Tracking State

    /// Starts tracking focus.
    public func startTrackingFocus() {
        isTrackingFocus = true
    }

    /// Stops tracking focus.
    public func stopTrackingFocus() {
        isTrackingFocus = false
    }
}

// MARK: - Focused Window ID Equality Extension

extension Optional where Wrapped == UInt32 {
    public static func == (lhs: UInt32?, rhs: Int) -> Bool {
        if let lhs = lhs { return lhs == UInt32(rhs) }
        return rhs == 0
    }
    public static func == (lhs: Int, rhs: UInt32?) -> Bool {
        return rhs == lhs
    }
    public static func == (lhs: UInt32?, rhs: UInt32) -> Bool {
        if let lhs = lhs { return lhs == rhs }
        return rhs == 0
    }
    public static func == (lhs: UInt32, rhs: UInt32?) -> Bool {
        return rhs == lhs
    }
}
