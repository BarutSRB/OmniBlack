import AppKit
import QuartzCore
import CoreGraphics
import OmniCore

// MARK: - DesktopShellWindow

/// Standalone desktop wallpaper and background surface positioned at `kCGDesktopWindowLevel`.
///
/// Designed to replace Apple's Finder / Dock desktop wallpaper surface when running
/// in a pure standalone desktop shell environment.
@MainActor
public final class DesktopShellWindow: NSWindow {

    public let displayID: CGDirectDisplayID
    private var gradientLayer: CAGradientLayer?

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public init(screen: NSScreen) {
        let did = Self.screenDisplayID(screen)
        self.displayID = did

        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.setFrame(screen.frame, display: true)

        self.isOpaque = true
        self.backgroundColor = NSColor(srgbRed: 0.04, green: 0.04, blue: 0.05, alpha: 1.0) // OmniBlack Obsidian
        self.hasShadow = false
        self.ignoresMouseEvents = false
        self.isReleasedWhenClosed = false

        // Position at CGWindowLevel desktop tier
        self.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)))
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        setupContentView(size: screen.frame.size)

        let wid = UInt32(self.windowNumber)
        if wid > 0 {
            _ = try? WindowServerConnection.current.withTransaction { txn in
                txn.setSystemLevel(wid: wid, level: Int32(CGWindowLevelForKey(.desktopWindow)))
                txn.setTrustedForObscuring(wid: wid, isTrusted: true)
            }
        }
    }

    private func setupContentView(size: CGSize) {
        let localBounds = CGRect(origin: .zero, size: size)
        let view = NSView(frame: localBounds)
        view.wantsLayer = true
        if let layer = view.layer {
            // Elegant subtle obsidian gradient background
            let gradient = CAGradientLayer()
            gradient.frame = localBounds
            gradient.colors = [
                CGColor(srgbRed: 0.03, green: 0.03, blue: 0.04, alpha: 1.0),
                CGColor(srgbRed: 0.07, green: 0.07, blue: 0.09, alpha: 1.0)
            ]
            gradient.startPoint = CGPoint(x: 0.5, y: 0.0)
            gradient.endPoint = CGPoint(x: 0.5, y: 1.0)
            layer.addSublayer(gradient)
            self.gradientLayer = gradient
        }
        self.contentView = view
    }

    /// Updates window bounds and gradient frame to match screen changes.
    public func updateFrame(screen: NSScreen) {
        self.setFrame(screen.frame, display: true)
        let localBounds = CGRect(origin: .zero, size: screen.frame.size)
        self.contentView?.frame = localBounds
        self.gradientLayer?.frame = localBounds
    }

    /// Extracts `CGDirectDisplayID` from an `NSScreen`.
    public static func screenDisplayID(_ screen: NSScreen) -> CGDirectDisplayID {
        if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return num.uint32Value
        }
        return CGMainDisplayID()
    }
}

// MARK: - DesktopShellManager

/// Manages the lifecycle of multi-display `DesktopShellWindow` instances, dynamically
/// reacting to display additions, removals, and resolution changes.
@MainActor
public final class DesktopShellManager {

    public private(set) var shellWindows: [CGDirectDisplayID: DesktopShellWindow] = [:]
    public private(set) var isRunning: Bool = false

    private var screenObserverToken: NSObjectProtocol?

    public var windows: [DesktopShellWindow] {
        Array(shellWindows.values)
    }

    public init() {}

    isolated deinit {
        if let token = screenObserverToken {
            NotificationCenter.default.removeObserver(token)
        }
    }

    /// Starts the desktop shell, spawning background windows on all connected displays
    /// and listening for display reconfiguration events.
    public func start() {
        guard !isRunning else { return }
        isRunning = true

        reconfigureDisplays()

        screenObserverToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reconfigureDisplays()
            }
        }
    }

    /// Stops the desktop shell and cleans up all wallpaper surfaces.
    public func stop() {
        guard isRunning else { return }
        isRunning = false

        if let token = screenObserverToken {
            NotificationCenter.default.removeObserver(token)
            screenObserverToken = nil
        }

        for (_, window) in shellWindows {
            window.orderOut(nil)
            window.close()
        }
        shellWindows.removeAll()
    }

    /// Reconciles existing desktop shell windows with the currently connected displays.
    public func reconfigureDisplays() {
        let currentScreens = NSScreen.screens
        var currentDisplayIDs = Set<CGDirectDisplayID>()

        for screen in currentScreens {
            let did = DesktopShellWindow.screenDisplayID(screen)
            currentDisplayIDs.insert(did)

            if let existingWindow = shellWindows[did] {
                // Update frame for resized or repositioned screen
                existingWindow.updateFrame(screen: screen)
            } else {
                // Spawn new desktop surface for newly connected display
                let window = DesktopShellWindow(screen: screen)
                window.orderFront(nil)
                shellWindows[did] = window
            }
        }

        // Remove windows for displays that have been disconnected
        let disconnectedIDs = shellWindows.keys.filter { !currentDisplayIDs.contains($0) }
        for did in disconnectedIDs {
            if let window = shellWindows.removeValue(forKey: did) {
                window.orderOut(nil)
                window.close()
            }
        }
    }
}
