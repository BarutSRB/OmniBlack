import AppKit
import QuartzCore
import OmniBridge
import OmniCore

// MARK: - BorderFocusState

/// The focus and visual styling state of a hardware border.
public enum BorderFocusState: Sendable, Equatable {
    /// Target window is actively focused and user-interactive (emerald green rim).
    case focused
    /// Target window is inactive / background (dark slate rim).
    case unfocused
    /// Custom specified border color and opacity.
    case custom(color: CGColor, opacity: Float)
}

// MARK: - HardwareBorderView

/// Custom view that manages hardware-accelerated window borders using private `CALayer.rimColor`
/// APIs or CoreAnimation standard fallbacks.
@MainActor
public final class HardwareBorderView: NSView {

    // Default visual theme colors
    public static let defaultFocusedColor = CGColor(srgbRed: 51.0 / 255.0, green: 209.0 / 255.0, blue: 122.0 / 255.0, alpha: 1.0) // Emerald Green #33D17A
    public static let defaultUnfocusedColor = CGColor(srgbRed: 30.0 / 255.0, green: 30.0 / 255.0, blue: 46.0 / 255.0, alpha: 0.8) // Dark Slate #1E1E2E
    public static let defaultRimWidth: CGFloat = 2.5
    public static let defaultCornerRadius: CGFloat = 10.0

    private var _focusState: BorderFocusState = .focused

    public var focusState: BorderFocusState {
        get { _focusState }
        set { updateFocusState(newValue, animated: false) }
    }

    public var focusedColor: CGColor = HardwareBorderView.defaultFocusedColor {
        didSet { applyStyles(animated: false) }
    }

    public var unfocusedColor: CGColor = HardwareBorderView.defaultUnfocusedColor {
        didSet { applyStyles(animated: false) }
    }

    public var rimWidth: CGFloat = HardwareBorderView.defaultRimWidth {
        didSet { applyStyles(animated: false) }
    }

    public var cornerRadius: CGFloat = HardwareBorderView.defaultCornerRadius {
        didSet { applyStyles(animated: false) }
    }

    public var borderWidth: CGFloat {
        get { rimWidth }
        set { rimWidth = newValue }
    }

    public var activeColor: CGColor {
        get { focusedColor }
        set { focusedColor = newValue }
    }

    public init(
        frame: CGRect,
        cornerRadius: CGFloat = HardwareBorderView.defaultCornerRadius,
        rimWidth: CGFloat = HardwareBorderView.defaultRimWidth,
        focusedColor: CGColor = HardwareBorderView.defaultFocusedColor,
        unfocusedColor: CGColor = HardwareBorderView.defaultUnfocusedColor,
        focusState: BorderFocusState = .focused
    ) {
        self.cornerRadius = cornerRadius
        self.rimWidth = rimWidth
        self.focusedColor = focusedColor
        self.unfocusedColor = unfocusedColor
        self._focusState = focusState

        super.init(frame: frame)

        self.wantsLayer = true
        guard let layer = self.layer else { return }
        layer.masksToBounds = false
        layer.backgroundColor = .clear

        applyStyles(animated: false)
    }

    public required init?(coder: NSCoder) {
        self._focusState = .focused
        super.init(coder: coder)
        self.wantsLayer = true
        applyStyles(animated: false)
    }

    /// Smoothly updates the focus state with optional animation.
    public func updateFocusState(_ newState: BorderFocusState, animated: Bool = false) {
        let changed = (_focusState != newState)
        _focusState = newState
        if changed || animated {
            applyStyles(animated: animated)
        }
    }

    /// Applies rim or border properties to the backing CALayer.
    public func applyStyles(animated: Bool = false) {
        guard let layer = self.layer else { return }

        let targetColor: CGColor
        let targetOpacity: Float

        switch focusState {
        case .focused:
            targetColor = focusedColor
            targetOpacity = 1.0
        case .unfocused:
            targetColor = unfocusedColor
            targetOpacity = 0.75
        case .custom(let color, let opacity):
            targetColor = color
            targetOpacity = opacity
        }

        if animated {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.18)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        }

        if omniwm_layer_border_available() {
            // Zero-lag hardware border using private SkyLight CALayer rim properties
            layer.rimColor = targetColor
            layer.rimWidth = Double(rimWidth)
            layer.rimOpacity = targetOpacity
            layer.cornerRadii = CACornerRadii(
                topLeft: CGSize(width: cornerRadius, height: cornerRadius),
                topRight: CGSize(width: cornerRadius, height: cornerRadius),
                bottomRight: CGSize(width: cornerRadius, height: cornerRadius),
                bottomLeft: CGSize(width: cornerRadius, height: cornerRadius)
            )
        } else {
            // High-fidelity fallback to standard CALayer border properties
            layer.cornerRadius = cornerRadius
            layer.borderColor = targetColor
            layer.borderWidth = rimWidth
            layer.opacity = targetOpacity
        }

        if animated {
            CATransaction.commit()
        }
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        applyStyles(animated: false)
    }
}

// MARK: - HardwareBorderWindow

/// A lightweight, non-activating floating border window that renders hardware-accelerated
/// borders around active windows using `CALayer.rimColor` or CoreAnimation fallback.
@MainActor
public final class HardwareBorderWindow: NSWindow {

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public let borderView: HardwareBorderView
    public private(set) var targetWindowID: UInt32 = 0
    public var isAttached: Bool { targetWindowID != 0 }
    public var connectionID: Int32

    public var focusState: BorderFocusState {
        get { borderView.focusState }
        set { borderView.updateFocusState(newValue) }
    }

    public var borderWidth: CGFloat {
        get { borderView.rimWidth }
        set { borderView.rimWidth = newValue }
    }

    public var cornerRadius: CGFloat {
        get { borderView.cornerRadius }
        set { borderView.cornerRadius = newValue }
    }

    public var activeColor: CGColor {
        get { borderView.focusedColor }
        set { borderView.focusedColor = newValue }
    }

    public init(
        frame: CGRect = .zero,
        connectionID: Int32 = WindowServerConnection.current.connectionID,
        cornerRadius: CGFloat = HardwareBorderView.defaultCornerRadius,
        rimWidth: CGFloat = HardwareBorderView.defaultRimWidth,
        focusedColor: CGColor = HardwareBorderView.defaultFocusedColor,
        unfocusedColor: CGColor = HardwareBorderView.defaultUnfocusedColor
    ) {
        self.connectionID = connectionID
        let content = HardwareBorderView(
            frame: CGRect(origin: .zero, size: frame.size),
            cornerRadius: cornerRadius,
            rimWidth: rimWidth,
            focusedColor: focusedColor,
            unfocusedColor: unfocusedColor
        )
        self.borderView = content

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
        self.isReleasedWhenClosed = false
        self.level = NSWindow.Level(Int(CGWindowLevelForKey(.floatingWindow)))
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        self.contentView = content
    }

    /// Attaches and binds this border window to the target window.
    ///
    /// Links the border to the target window via `CGSAddWindowToWindowMovementGroup`
    /// so that any movement of the target window moves the border atomically with zero lag.
    public func attach(
        to targetWID: UInt32,
        frame: CGRect,
        focusState: BorderFocusState = .focused,
        animated: Bool = false
    ) {
        if isAttached && targetWindowID != targetWID {
            detach()
        }

        self.targetWindowID = targetWID
        self.setFrame(frame, display: true)
        self.borderView.frame = CGRect(origin: .zero, size: frame.size)
        self.borderView.updateFocusState(focusState, animated: animated)

        // Position directly above target window in z-order before group locking
        if targetWID > 0 {
            self.order(.above, relativeTo: Int(targetWID))
        } else {
            self.orderFront(nil)
        }

        // Lock movement group in WindowServer
        let borderWID = UInt32(self.windowNumber)
        if connectionID > 0 && targetWID > 0 && borderWID > 0 {
            _ = OmniBridge_AddWindowToWindowMovementGroup(connectionID, targetWID, borderWID)
        }
    }

    /// Detaches the border from the target window and hides it.
    public func detach() {
        let borderWID = UInt32(self.windowNumber)
        let oldTarget = targetWindowID
        self.targetWindowID = 0

        if connectionID > 0 && oldTarget > 0 && borderWID > 0 {
            _ = OmniBridge_RemoveWindowFromWindowMovementGroup(connectionID, oldTarget, borderWID)
        }

        self.orderOut(nil)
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
        self.borderView.frame = CGRect(origin: .zero, size: newFrame.size)
    }

    /// Updates the focus styling of the border.
    public func setFocusState(_ state: BorderFocusState, animated: Bool = false) {
        borderView.updateFocusState(state, animated: animated)
    }
}

// MARK: - CGColor Hex Extension

extension CGColor {
    /// Parses a 6-digit or 8-digit hex color string (e.g. "#33D17A" or "33D17AFF").
    public static func parseHex(_ hexString: String, defaultAlpha: CGFloat = 1.0) -> CGColor? {
        var str = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if str.hasPrefix("#") {
            str.removeFirst()
        }
        guard str.count == 6 || str.count == 8 else { return nil }

        var rgbValue: UInt64 = 0
        guard Scanner(string: str).scanHexInt64(&rgbValue) else { return nil }

        if str.count == 6 {
            let r = CGFloat((rgbValue & 0xFF0000) >> 16) / 255.0
            let g = CGFloat((rgbValue & 0x00FF00) >> 8) / 255.0
            let b = CGFloat(rgbValue & 0x0000FF) / 255.0
            return CGColor(srgbRed: r, green: g, blue: b, alpha: defaultAlpha)
        } else {
            let r = CGFloat((rgbValue & 0xFF000000) >> 24) / 255.0
            let g = CGFloat((rgbValue & 0x00FF0000) >> 16) / 255.0
            let b = CGFloat((rgbValue & 0x0000FF00) >> 8) / 255.0
            let a = CGFloat(rgbValue & 0x000000FF) / 255.0
            return CGColor(srgbRed: r, green: g, blue: b, alpha: a)
        }
    }
}
