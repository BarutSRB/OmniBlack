import AppKit
import QuartzCore
import OmniBridge
import OmniCore

// MARK: - HardwareBorderWindow

/// A lightweight, non-activating floating border window that renders hardware-accelerated
/// borders around active windows using `CALayer.rimColor` or CoreAnimation fallback.
@MainActor
public final class HardwareBorderWindow: NSWindow {

    private let borderLayer = CALayer()
    public var targetWindowID: UInt32 = 0

    public init(frame: CGRect, cornerRadius: CGFloat = 10.0, rimColor: CGColor? = nil, rimWidth: CGFloat = 2.5) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.ignoresMouseEvents = true
        self.level = NSWindow.Level(Int(CGWindowLevelForKey(.floatingWindow)))
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        let hostView = NSView(frame: frame)
        hostView.wantsLayer = true
        self.contentView = hostView

        setupLayer(cornerRadius: cornerRadius, rimColor: rimColor, rimWidth: rimWidth)
    }

    private func setupLayer(cornerRadius: CGFloat, rimColor: CGColor?, rimWidth: CGFloat) {
        guard let layer = contentView?.layer else { return }

        layer.masksToBounds = false
        layer.backgroundColor = .clear

        let activeColor = rimColor ?? CGColor(red: 0.20, green: 0.85, blue: 0.45, alpha: 1.0) // OmniGreen

        if omniwm_layer_border_available() {
            // Native CALayer rimColor (zero-lag hardware border)
            layer.rimColor = activeColor
            layer.rimWidth = Double(rimWidth)
            layer.rimOpacity = 1.0
            layer.cornerRadii = CACornerRadii(
                topLeft: CGSize(width: cornerRadius, height: cornerRadius),
                topRight: CGSize(width: cornerRadius, height: cornerRadius),
                bottomRight: CGSize(width: cornerRadius, height: cornerRadius),
                bottomLeft: CGSize(width: cornerRadius, height: cornerRadius)
            )
        } else {
            // Fallback to standard CALayer border
            layer.cornerRadius = cornerRadius
            layer.borderColor = activeColor
            layer.borderWidth = rimWidth
        }
    }

    /// Updates the frame and tracking position of the border.
    public func updateFrame(_ newFrame: CGRect, animated: Bool = false) {
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.animator().setFrame(newFrame, display: true)
            }
        } else {
            self.setFrame(newFrame, display: true)
        }
    }
}
