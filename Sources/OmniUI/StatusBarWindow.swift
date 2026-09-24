import AppKit
import QuartzCore
import OmniBridge
import OmniCore

// MARK: - WorkspaceIndicatorView

/// Interactive visual bar representing virtual workspaces 1 through 10.
@MainActor
public final class WorkspaceIndicatorView: NSView {

    public var activeWorkspace: Int = 1 {
        didSet {
            let clamped = max(1, min(workspaceCount, activeWorkspace))
            if activeWorkspace != clamped {
                activeWorkspace = clamped
                return
            }
            updatePillAppearances()
        }
    }

    public var onSelectWorkspace: ((Int) -> Void)?

    private var pillButtons: [NSButton] = []
    public let workspaceCount: Int = 10

    public override init(frame: CGRect = .zero) {
        super.init(frame: frame)
        setupPills()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupPills()
    }

    private func setupPills() {
        wantsLayer = true
        subviews.forEach { $0.removeFromSuperview() }
        pillButtons.removeAll()

        let pillWidth: CGFloat = 22.0
        let pillHeight: CGFloat = 18.0
        let spacing: CGFloat = 4.0

        for i in 1...workspaceCount {
            let x = CGFloat(i - 1) * (pillWidth + spacing)
            let btn = NSButton(frame: NSRect(x: x, y: 0, width: pillWidth, height: pillHeight))
            btn.title = "\(i)"
            btn.isBordered = false
            btn.wantsLayer = true
            btn.tag = i
            btn.target = self
            btn.action = #selector(pillClicked(_:))
            btn.font = NSFont.systemFont(ofSize: 10, weight: .bold)

            if let layer = btn.layer {
                layer.cornerRadius = 4.0
                layer.masksToBounds = true
            }

            addSubview(btn)
            pillButtons.append(btn)
        }

        updatePillAppearances()
    }

    @objc private func pillClicked(_ sender: NSButton) {
        let index = sender.tag
        activeWorkspace = index
        onSelectWorkspace?(index)
    }

    private func updatePillAppearances() {
        for (idx, btn) in pillButtons.enumerated() {
            let wsIndex = idx + 1
            let isActive = (wsIndex == activeWorkspace)

            guard let layer = btn.layer else { continue }

            if isActive {
                // Emerald Green #33D17A active indicator
                layer.backgroundColor = CGColor(srgbRed: 51.0 / 255.0, green: 209.0 / 255.0, blue: 122.0 / 255.0, alpha: 1.0)
                let attrs: [NSAttributedString.Key: Any] = [
                    .foregroundColor: NSColor(srgbRed: 0.04, green: 0.04, blue: 0.06, alpha: 1.0),
                    .font: NSFont.systemFont(ofSize: 10, weight: .heavy)
                ]
                btn.attributedTitle = NSAttributedString(string: "\(wsIndex)", attributes: attrs)
            } else {
                // Muted Slate #1A1A24 inactive indicator
                layer.backgroundColor = CGColor(srgbRed: 26.0 / 255.0, green: 26.0 / 255.0, blue: 36.0 / 255.0, alpha: 0.6)
                let attrs: [NSAttributedString.Key: Any] = [
                    .foregroundColor: NSColor(srgbRed: 0.65, green: 0.65, blue: 0.72, alpha: 1.0),
                    .font: NSFont.systemFont(ofSize: 10, weight: .medium)
                ]
                btn.attributedTitle = NSAttributedString(string: "\(wsIndex)", attributes: attrs)
            }
        }
    }
}

// MARK: - StatusBarWindow

/// Minimalist obsidian status bar anchored at `kCGStatusWindowLevel` at the top of the display.
///
/// Features:
/// - Workspaces 1..10 indicators with active workspace highlighting
/// - Current focused window title and application name
/// - Real-time system diagnostics (CPU load, RAM usage, Battery status, Host clock)
@MainActor
public final class StatusBarWindow: NSWindow {

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public let workspaceView = WorkspaceIndicatorView()
    private let titleLabel = NSTextField(labelWithString: "OmniBlack")
    private let statsLabel = NSTextField(labelWithString: "--")

    private var refreshTimer: Timer?
    private var appActivateObserver: NSObjectProtocol?
    public var height: CGFloat

    public var onWorkspaceSelected: ((Int) -> Void)? {
        get { workspaceView.onSelectWorkspace }
        set { workspaceView.onSelectWorkspace = newValue }
    }

    public init(screen: NSScreen, height: CGFloat = 28.0) {
        self.height = height
        let originY = screen.frame.maxY - height
        let frame = NSRect(x: screen.frame.minX, y: originY, width: screen.frame.width, height: height)

        super.init(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        self.setFrame(frame, display: true)
        self.isOpaque = false
        self.backgroundColor = NSColor(srgbRed: 0.05, green: 0.05, blue: 0.07, alpha: 0.94) // Deep Obsidian
        self.hasShadow = true
        self.ignoresMouseEvents = false
        self.isReleasedWhenClosed = false

        // Position at Status Window tier above standard windows
        self.level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)))
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        setupContentView(width: frame.width, height: height)

        let wid = UInt32(self.windowNumber)
        if wid > 0 {
            _ = try? WindowServerConnection.current.withTransaction { txn in
                txn.setSystemLevel(wid: wid, level: Int32(CGWindowLevelForKey(.statusWindow)))
                txn.setTrustedForObscuring(wid: wid, isTrusted: true)
            }
        }
    }

    isolated deinit {
        refreshTimer?.invalidate()
        if let token = appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }

    private func setupContentView(width: CGFloat, height: CGFloat) {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.wantsLayer = true

        // Subtle 1px bottom separator line
        if let layer = container.layer {
            let border = CALayer()
            border.frame = CGRect(x: 0, y: 0, width: width, height: 1.0)
            border.backgroundColor = CGColor(srgbRed: 35.0 / 255.0, green: 35.0 / 255.0, blue: 48.0 / 255.0, alpha: 1.0)
            layer.addSublayer(border)
        }

        // 1. Left Section: Workspaces 1..10
        let wsWidth: CGFloat = 260.0
        workspaceView.frame = NSRect(x: 14, y: (height - 18) / 2.0, width: wsWidth, height: 18)
        container.addSubview(workspaceView)

        // 2. Right Section: System Stats
        let statsWidth: CGFloat = min(420.0, max(180.0, width * 0.4))
        let statsX = max(wsWidth + 20, width - statsWidth - 14)
        statsLabel.frame = NSRect(x: statsX, y: (height - 16) / 2.0, width: statsWidth, height: 16)
        statsLabel.alignment = .right
        statsLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        statsLabel.textColor = NSColor(srgbRed: 0.72, green: 0.72, blue: 0.80, alpha: 1.0)
        statsLabel.isBezeled = false
        statsLabel.drawsBackground = false
        statsLabel.isEditable = false
        statsLabel.isSelectable = false
        container.addSubview(statsLabel)

        // 3. Center Section: Active Window / App Title
        let leftBoundary: CGFloat = wsWidth + 24.0
        let rightBoundary: CGFloat = statsLabel.frame.minX - 10.0
        let centerWidth = max(50.0, rightBoundary - leftBoundary)
        titleLabel.frame = NSRect(x: leftBoundary, y: (height - 16) / 2.0, width: centerWidth, height: 16)
        titleLabel.alignment = .left
        titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        titleLabel.textColor = NSColor(srgbRed: 0.90, green: 0.90, blue: 0.94, alpha: 1.0)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isBezeled = false
        titleLabel.drawsBackground = false
        titleLabel.isEditable = false
        titleLabel.isSelectable = false
        container.addSubview(titleLabel)

        self.contentView = container
    }

    /// Selects active workspace index (1..10).
    public func setActiveWorkspace(_ index: Int) {
        workspaceView.activeWorkspace = index
    }

    /// Updates the displayed title and application name in the status bar center.
    public func updateFocusedWindow(title: String?, appName: String?) {
        let app = appName ?? ""
        let win = title ?? ""

        if app.isEmpty && win.isEmpty {
            titleLabel.stringValue = "OmniBlack"
        } else if !app.isEmpty && !win.isEmpty {
            titleLabel.stringValue = "\(app)  —  \(win)"
        } else {
            titleLabel.stringValue = app.isEmpty ? win : app
        }
    }

    /// Refreshes the active focused application and window title from the WindowServer list.
    public func refreshActiveWindow() {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            updateFocusedWindow(title: nil, appName: nil)
            return
        }
        let pid = frontApp.processIdentifier
        let appName = frontApp.localizedName
        var windowTitle: String? = nil

        if let unmanagedName = OmniBridge_CopyFrontWindowNameForPID(pid) {
            let cfName = unmanagedName.takeRetainedValue()
            windowTitle = cfName as String
        }
        updateFocusedWindow(title: windowTitle, appName: appName)
    }

    /// Updates displayed system stats.
    public func updateSystemStats(_ stats: SystemStats) {
        let text = "\(stats.formattedCPU)   \(stats.formattedRAM)   \(stats.formattedBattery)   \(stats.formattedTime)"
        statsLabel.stringValue = text
    }

    /// Starts polling system stats and clock updates at the specified interval.
    public func startAutoRefresh(interval: TimeInterval = 1.0) {
        stopAutoRefresh()

        // Observe application activation for instantaneous window title refresh
        appActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshActiveWindow()
            }
        }

        // Initial snapshot update
        let initial = SystemStatsProvider.currentStats()
        updateSystemStats(initial)
        refreshActiveWindow()

        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            let stats = SystemStatsProvider.currentStats()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateSystemStats(stats)
                self.refreshActiveWindow()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.refreshTimer = timer
    }

    /// Stops background system stats refresh.
    public func stopAutoRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        if let token = appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
            appActivateObserver = nil
        }
    }

    /// Repositions the status bar to conform to updated screen bounds.
    public func updateFrame(for screen: NSScreen) {
        let originY = screen.frame.maxY - height
        let frame = NSRect(x: screen.frame.minX, y: originY, width: screen.frame.width, height: height)
        self.setFrame(frame, display: true)
        setupContentView(width: frame.width, height: height)
    }

    /// Re-layouts the status bar widgets for the specified dimensions.
    public func updateLayout(width: CGFloat, height: CGFloat) {
        setupContentView(width: width, height: height)
    }
}
