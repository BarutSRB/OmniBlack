import AppKit
import QuartzCore
import OmniBridge
import OmniCore

// MARK: - HardwareBorderWindow

/// A lightweight, non-activating floating border panel that renders hardware-accelerated
/// borders around active windows using `CALayer.rimColor` or CoreAnimation fallback.
///
/// Stores both the target `windowFrame` and the expanded `surfaceFrame`, and positions
/// synchronously without AppKit animation context glide.
@MainActor
public final class HardwareBorderWindow: NSPanel {

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public let borderView: HardwareBorderView
    public private(set) var targetWindowID: UInt32 = 0
    public var isAttached: Bool { targetWindowID != 0 }
    public var connectionID: Int32

    /// The logical bounding box of the target application window being bordered.
    public private(set) var windowFrame: CGRect = .zero

    /// The physical-pixel-snapped screen frame of this panel, expanded by clearance to prevent clipping.
    public private(set) var surfaceFrame: CGRect = .zero

    /// The backing scale factor of the screen hosting the border.
    public private(set) var backingScale: CGFloat = 2.0

    public var focusState: BorderFocusState {
        get { borderView.focusState }
        set { borderView.updateFocusState(newValue) }
    }

    public var borderWidth: CGFloat {
        get { borderView.rimWidth }
        set {
            borderView.rimWidth = newValue
            if isAttached && windowFrame != .zero {
                updateFrame(windowFrame, animated: false)
            }
        }
    }

    public var cornerRadius: CGFloat {
        get { borderView.cornerRadius }
        set {
            borderView.cornerRadius = newValue
            borderView.applyStyles(animated: false)
        }
    }

    public var cornerRadii: CACornerRadii? {
        get { borderView.cornerRadii }
        set {
            borderView.cornerRadii = newValue
            borderView.applyStyles(animated: false)
        }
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
        let scale = Self.backingScale(for: frame)
        let resolved = BorderGeometry.resolve(windowFrame: frame, rimWidth: rimWidth, scale: scale)

        self.windowFrame = frame
        self.surfaceFrame = resolved.surfaceFrame
        self.backingScale = scale

        let content = HardwareBorderView(
            frame: CGRect(origin: .zero, size: resolved.surfaceFrame.size),
            cornerRadius: cornerRadius,
            rimWidth: rimWidth,
            focusedColor: focusedColor,
            unfocusedColor: unfocusedColor
        )
        content.updateGeometry(resolved: resolved)
        self.borderView = content

        super.init(
            contentRect: resolved.surfaceFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.becomesKeyOnlyIfNeeded = false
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
    /// and orders it atomically in WindowServer at the target's system level.
    public func attach(
        to targetWID: UInt32,
        frame: CGRect,
        backingScale: CGFloat? = nil,
        focusState: BorderFocusState = .focused,
        animated: Bool = false,
        orderMode: WindowOrderMode = .below
    ) {
        if isAttached && targetWindowID != targetWID {
            detach()
        }

        self.targetWindowID = targetWID
        updateFrame(frame, backingScale: backingScale, animated: animated)
        self.borderView.updateFocusState(focusState, animated: animated)

        // Atomically synchronize system level and order relative to target window
        reorder(mode: orderMode, targetWindowID: targetWID)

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

    /// Updates the target window frame and synchronously repositions the border surface without AppKit glide.
    public func updateFrame(_ newFrame: CGRect, backingScale: CGFloat? = nil, animated: Bool = false) {
        let scale = backingScale ?? Self.backingScale(for: newFrame)
        let resolved = BorderGeometry.resolve(windowFrame: newFrame, rimWidth: borderWidth, scale: scale)

        self.windowFrame = newFrame
        self.surfaceFrame = resolved.surfaceFrame
        self.backingScale = scale

        // Synchronous immediate geometry update — NO NSAnimationContext glide
        self.setFrame(resolved.surfaceFrame, display: true)
        self.borderView.updateGeometry(resolved: resolved)

        if animated {
            self.borderView.applyStyles(animated: true)
        }
    }

    /// Orders the border window relative to the target window at the target's exact WindowServer system level.
    ///
    /// Uses `SLSTransactionSetWindowSystemLevel` and `SLSTransactionOrderWindow` for atomic ordering.
    public func reorder(mode: WindowOrderMode = .below, targetWindowID: UInt32? = nil) {
        let target = targetWindowID ?? self.targetWindowID
        guard target > 0 else {
            if mode == .out {
                self.orderOut(nil)
            } else {
                self.orderFront(nil)
            }
            return
        }

        let borderWID = UInt32(self.windowNumber)
        guard borderWID > 0 else { return }

        // 1. Fetch target window's system level from WindowServer
        var targetLevel: Int32 = 0
        let err = OmniBridge_GetWindowLevel(connectionID, target, &targetLevel)
        if err == .success {
            self.level = NSWindow.Level(Int(targetLevel))
            if !self.isVisible {
                self.orderFront(nil)
            }
            // 2. Commit atomic level and ordering in WindowServer transaction
            _ = try? WindowServerConnection.current.withTransaction { txn in
                txn.setSystemLevel(wid: borderWID, level: targetLevel)
                txn.orderWindow(wid: borderWID, mode: mode, relativeTo: target)
            }
        } else {
            if !self.isVisible {
                self.orderFront(nil)
            }
            // Fallback to standard AppKit ordering
            if mode == .above {
                self.order(.above, relativeTo: Int(target))
            } else if mode == .below {
                self.order(.below, relativeTo: Int(target))
            } else {
                self.orderOut(nil)
            }
        }
    }

    /// Updates the focus styling of the border.
    public func setFocusState(_ state: BorderFocusState, animated: Bool = false) {
        borderView.updateFocusState(state, animated: animated)
    }

    /// Determines the display backing scale factor for the screen containing the center of `frame`.
    public static func backingScale(for frame: CGRect) -> CGFloat {
        guard frame.width > 0, frame.height > 0 else {
            return NSScreen.main?.backingScaleFactor ?? 2.0
        }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
            return screen.backingScaleFactor
        }
        // Secondary test: screen with maximum intersection area
        var bestScreen: NSScreen?
        var maxIntersectionArea: CGFloat = 0
        for screen in NSScreen.screens {
            let intersection = screen.frame.intersection(frame)
            let area = intersection.width * intersection.height
            if area > maxIntersectionArea {
                maxIntersectionArea = area
                bestScreen = screen
            }
        }
        if let screen = bestScreen {
            return screen.backingScaleFactor
        }
        return NSScreen.main?.backingScaleFactor ?? 2.0
    }
}
