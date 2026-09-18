import AppKit
import QuartzCore
import OmniCore

// MARK: - DesktopShellWindow

/// Standalone desktop wallpaper and background surface positioned at `kCGDesktopWindowLevel`.
///
/// Designed to replace Apple's Finder / Dock desktop wallpaper surface when running
/// in a pure standalone desktop shell environment.
@MainActor
public final class DesktopShellWindow: NSWindow {

    public init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.setFrame(screen.frame, display: true)

        self.isOpaque = true
        self.backgroundColor = NSColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1.0) // OmniBlack signature
        self.hasShadow = false
        self.ignoresMouseEvents = false

        // Position at CGWindowLevel desktop tier
        self.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)))
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        setupContentView(frame: screen.frame)
    }

    private func setupContentView(frame: NSRect) {
        let view = NSView(frame: frame)
        view.wantsLayer = true
        if let layer = view.layer {
            // Elegant subtle dark gradient background
            let gradient = CAGradientLayer()
            gradient.frame = frame
            gradient.colors = [
                CGColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1.0),
                CGColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1.0)
            ]
            gradient.startPoint = CGPoint(x: 0.5, y: 0.0)
            gradient.endPoint = CGPoint(x: 0.5, y: 1.0)
            layer.addSublayer(gradient)
        }
        self.contentView = view
    }
}
