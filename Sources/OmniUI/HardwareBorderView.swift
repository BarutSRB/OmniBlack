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

/// Custom layer-backed view that hosts a dedicated `rimLayer` for hardware-accelerated window borders.
///
/// Ensures zero edge clipping by positioning the `rimLayer` within an expanded `surfaceFrame`.
@MainActor
public final class HardwareBorderView: NSView {

    // Default visual theme colors
    public static let defaultFocusedColor = CGColor(srgbRed: 51.0 / 255.0, green: 209.0 / 255.0, blue: 122.0 / 255.0, alpha: 1.0) // Emerald Green #33D17A
    public static let defaultUnfocusedColor = CGColor(srgbRed: 30.0 / 255.0, green: 30.0 / 255.0, blue: 46.0 / 255.0, alpha: 0.8) // Dark Slate #1E1E2E
    public static let defaultRimWidth: CGFloat = 2.5
    public static let defaultCornerRadius: CGFloat = 10.0

    /// Dedicated sublayer that renders the private `CALayer.rimColor` or fallback border stroke.
    public let rimLayer: CALayer = CALayer()

    private var _focusState: BorderFocusState = .focused
    public private(set) var currentResolvedGeometry: ResolvedBorderGeometry?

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

    public var cornerRadii: CACornerRadii? = nil {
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
        guard let root = self.layer else { return }
        root.masksToBounds = false
        root.backgroundColor = .clear

        rimLayer.masksToBounds = false
        rimLayer.cornerCurve = .continuous
        rimLayer.frame = bounds
        root.addSublayer(rimLayer)

        applyStyles(animated: false)
    }

    public required init?(coder: NSCoder) {
        self._focusState = .focused
        super.init(coder: coder)
        self.wantsLayer = true
        guard let root = self.layer else { return }
        root.masksToBounds = false
        root.backgroundColor = .clear

        rimLayer.masksToBounds = false
        rimLayer.cornerCurve = .continuous
        rimLayer.frame = bounds
        root.addSublayer(rimLayer)

        applyStyles(animated: false)
    }

    /// Updates the view and rimLayer frames using pre-solved `ResolvedBorderGeometry`.
    public func updateGeometry(resolved: ResolvedBorderGeometry) {
        self.currentResolvedGeometry = resolved

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.frame = CGRect(origin: .zero, size: resolved.surfaceFrame.size)
        self.rimLayer.frame = resolved.rimLayerFrame
        CATransaction.commit()
    }

    /// Smoothly updates the focus state with optional animation.
    public func updateFocusState(_ newState: BorderFocusState, animated: Bool = false) {
        let changed = (_focusState != newState)
        _focusState = newState
        if changed || animated {
            applyStyles(animated: animated)
        }
    }

    /// Applies rim or border properties to the dedicated `rimLayer`.
    public func applyStyles(animated: Bool = false) {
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

        let isHardwareAvailable = omniwm_layer_border_available()

        if animated {
            if isHardwareAvailable {
                let currentColor = rimLayer.presentation()?.rimColor ?? rimLayer.rimColor ?? focusedColor

                let colorAnim = CABasicAnimation(keyPath: "rimColor")
                colorAnim.fromValue = currentColor
                colorAnim.toValue = targetColor
                colorAnim.duration = 0.15
                colorAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                colorAnim.fillMode = .forwards
                rimLayer.add(colorAnim, forKey: "rimColor")

                let currentOpacity = rimLayer.presentation()?.rimOpacity ?? rimLayer.rimOpacity

                let opacityAnim = CABasicAnimation(keyPath: "rimOpacity")
                opacityAnim.fromValue = currentOpacity
                opacityAnim.toValue = targetOpacity
                opacityAnim.duration = 0.15
                opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                opacityAnim.fillMode = .forwards
                rimLayer.add(opacityAnim, forKey: "rimOpacity")
            } else {
                let currentBorderColor = rimLayer.presentation()?.borderColor ?? rimLayer.borderColor
                let borderAnim = CABasicAnimation(keyPath: "borderColor")
                borderAnim.fromValue = currentBorderColor
                borderAnim.toValue = targetColor
                borderAnim.duration = 0.15
                borderAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                borderAnim.fillMode = .forwards
                rimLayer.add(borderAnim, forKey: "borderColor")

                let currentOpacity = rimLayer.presentation()?.opacity ?? rimLayer.opacity
                let opacityAnim = CABasicAnimation(keyPath: "opacity")
                opacityAnim.fromValue = currentOpacity
                opacityAnim.toValue = targetOpacity
                opacityAnim.duration = 0.15
                opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                opacityAnim.fillMode = .forwards
                rimLayer.add(opacityAnim, forKey: "opacity")
            }
        } else {
            rimLayer.removeAnimation(forKey: "rimColor")
            rimLayer.removeAnimation(forKey: "rimOpacity")
            rimLayer.removeAnimation(forKey: "borderColor")
            rimLayer.removeAnimation(forKey: "opacity")
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if isHardwareAvailable {
            rimLayer.rimColor = targetColor
            rimLayer.rimWidth = Double(rimWidth)
            rimLayer.rimOpacity = targetOpacity
            if let customRadii = cornerRadii {
                rimLayer.cornerRadii = customRadii
            } else {
                rimLayer.cornerRadii = CACornerRadii(
                    topLeft: CGSize(width: cornerRadius, height: cornerRadius),
                    topRight: CGSize(width: cornerRadius, height: cornerRadius),
                    bottomRight: CGSize(width: cornerRadius, height: cornerRadius),
                    bottomLeft: CGSize(width: cornerRadius, height: cornerRadius)
                )
            }
            rimLayer.cornerCurve = .continuous
        } else {
            rimLayer.borderColor = targetColor
            rimLayer.borderWidth = rimWidth
            rimLayer.opacity = targetOpacity
            rimLayer.cornerRadius = cornerRadius
            rimLayer.cornerCurve = .continuous
        }

        CATransaction.commit()
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if currentResolvedGeometry == nil {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rimLayer.frame = bounds
            CATransaction.commit()
        }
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
