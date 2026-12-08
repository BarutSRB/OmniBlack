import Foundation
import CoreGraphics
import AppKit
import ApplicationServices
import OmniBridge

// MARK: - Filter Decisions & Enums

public enum WindowFilterDecision: Sendable, Equatable {
    case tile
    case float(reason: FloatingReason)
    case exclude(reason: ExclusionReason)

    public var isManageable: Bool {
        switch self {
        case .tile, .float: return true
        case .exclude: return false
        }
    }

    public var isTiled: Bool {
        self == .tile
    }

    public var isFloating: Bool {
        if case .float = self { return true }
        return false
    }
}

public enum ExclusionReason: String, Sendable, Equatable, CustomStringConvertible {
    case invalidLayer
    case selfProcess
    case systemAgent
    case degenerateGeometry
    case transparentAlpha
    case offscreen

    public var description: String { rawValue }
}

public enum FloatingReason: String, Sendable, Equatable, CustomStringConvertible {
    case bundleExcluded
    case axDialogOrSheet
    case axFloatingWindow
    case userRequested
    case windowLevel

    public var description: String { rawValue }
}

// MARK: - Raw Window Metadata

public struct RawWindowMetadata: Sendable, Equatable {
    public let wid: WindowID
    public let pid: pid_t
    public let layer: Int32
    public let bounds: CGRect
    public let ownerName: String
    public let title: String?
    public let alpha: Double
    public let isOnscreen: Bool

    public var windowID: WindowID { wid }
    public var ownerPID: pid_t { pid }
    public var windowName: String? { title }
    public var isOnScreen: Bool { isOnscreen }

    public init(
        wid: WindowID,
        pid: pid_t,
        layer: Int32,
        bounds: CGRect,
        ownerName: String,
        title: String? = nil,
        alpha: Double = 1.0,
        isOnscreen: Bool = true
    ) {
        self.wid = wid
        self.pid = pid
        self.layer = layer
        self.bounds = bounds
        self.ownerName = ownerName
        self.title = title
        self.alpha = alpha
        self.isOnscreen = isOnscreen
    }

    public static func from(dictionary: [String: Any]) -> RawWindowMetadata? {
        let widKey = kCGWindowNumber as String
        let pidKey = kCGWindowOwnerPID as String
        let layerKey = kCGWindowLayer as String
        let boundsKey = kCGWindowBounds as String
        let ownerKey = kCGWindowOwnerName as String
        let nameKey = kCGWindowName as String
        let alphaKey = kCGWindowAlpha as String
        let onscreenKey = kCGWindowIsOnscreen as String

        guard let widNum = dictionary[widKey] as? NSNumber ?? (dictionary["kCGWindowNumber"] as? NSNumber),
              let pidNum = dictionary[pidKey] as? NSNumber ?? (dictionary["kCGWindowOwnerPID"] as? NSNumber) else {
            return nil
        }

        let wid = widNum.uint32Value
        guard wid > 0 else { return nil }
        let pid = pidNum.int32Value
        let layer = (dictionary[layerKey] as? NSNumber)?.int32Value ?? (dictionary["kCGWindowLayer"] as? NSNumber)?.int32Value ?? 0
        let ownerName = dictionary[ownerKey] as? String ?? (dictionary["kCGWindowOwnerName"] as? String) ?? ""
        let title = dictionary[nameKey] as? String ?? (dictionary["kCGWindowName"] as? String)
        let alpha = (dictionary[alphaKey] as? NSNumber)?.doubleValue ?? (dictionary["kCGWindowAlpha"] as? NSNumber)?.doubleValue ?? 1.0
        let isOnscreen = (dictionary[onscreenKey] as? NSNumber)?.boolValue ?? (dictionary["kCGWindowIsOnscreen"] as? NSNumber)?.boolValue ?? true

        var bounds: CGRect = .zero
        if let boundsDict = dictionary[boundsKey] as? [String: Any] ?? (dictionary["kCGWindowBounds"] as? [String: Any]),
           let cfDict = boundsDict as CFDictionary? {
            guard CGRectMakeWithDictionaryRepresentation(cfDict, &bounds) else { return nil }
        } else if let rect = dictionary[boundsKey] as? CGRect ?? (dictionary["kCGWindowBounds"] as? CGRect) {
            bounds = rect
        } else {
            return nil
        }

        return RawWindowMetadata(
            wid: wid,
            pid: pid,
            layer: layer,
            bounds: bounds,
            ownerName: ownerName,
            title: title,
            alpha: alpha,
            isOnscreen: isOnscreen
        )
    }
}

public typealias WindowDiscoveryItem = RawWindowMetadata

// MARK: - WindowDiscoveryParser

public struct WindowDiscoveryParser {
    public static func parse(dictionary: [String: Any]) -> RawWindowMetadata? {
        RawWindowMetadata.from(dictionary: dictionary)
    }

    public static func targetDisplayID(for point: CGPoint, displays: [CGDirectDisplayID: CGRect]) -> CGDirectDisplayID {
        for (did, rect) in displays {
            if rect.contains(point) {
                return did
            }
        }
        return displays.keys.sorted().first ?? CGMainDisplayID()
    }
}

// MARK: - WindowFilterMatrix

public struct WindowFilterMatrix: Sendable {
    public var blacklistedOwnerNames: Set<String>
    public var blacklistedBundleIDs: Set<String>
    public var floatingBundleIDs: Set<String>
    public var minWidth: CGFloat
    public var minHeight: CGFloat
    public var minAlpha: Double
    public var selfPID: pid_t

    public static let defaultBlacklistedOwnerNames: Set<String> = [
        "Window Server", "Dock", "SystemUIServer", "ControlCenter",
        "NotificationCenter", "Spotlight", "Siri", "Wallpaper", "TextInputMenuAgent",
        "loginwindow", "AirPlay", "talagent", "ShortcutsEvents"
    ]

    public static let defaultBlacklistedBundleIDs: Set<String> = [
        "com.apple.dock", "com.apple.WindowManager", "com.apple.controlcenter",
        "com.apple.notificationcenterui", "com.apple.Spotlight",
        "com.apple.systemuiserver", "com.apple.wallpaper", "com.apple.loginwindow",
        "com.apple.AirPlayUIAgent", "com.apple.talagent", "com.apple.ShortcutsEvents"
    ]

    public static let defaultFloatingBundleIDs: Set<String> = [
        "com.apple.systempreferences", "com.apple.Settings",
        "com.apple.archiveutility", "com.apple.keychainaccess",
        "com.apple.Keychain-Access", "com.1password.1password",
        "com.agilebits.onepassword7"
    ]

    public init(
        blacklistedOwnerNames: Set<String> = defaultBlacklistedOwnerNames,
        blacklistedBundleIDs: Set<String> = defaultBlacklistedBundleIDs,
        floatingBundleIDs: Set<String> = defaultFloatingBundleIDs,
        minWidth: CGFloat = 100.0,
        minHeight: CGFloat = 100.0,
        minAlpha: Double = 0.1,
        selfPID: pid_t = getpid()
    ) {
        self.blacklistedOwnerNames = blacklistedOwnerNames
        self.blacklistedBundleIDs = blacklistedBundleIDs
        self.floatingBundleIDs = floatingBundleIDs
        self.minWidth = minWidth
        self.minHeight = minHeight
        self.minAlpha = minAlpha
        self.selfPID = selfPID
    }

    /// Evaluates the strict 6-layer filtering matrix for a raw window candidate.
    public func evaluate(
        metadata: RawWindowMetadata,
        bundleID: String? = nil,
        axSubrole: String? = nil,
        axRole: String? = nil
    ) -> WindowFilterDecision {
        // Layer 1: Window Level Check (only level 0 is tiled)
        if metadata.layer != 0 {
            return .exclude(reason: .invalidLayer)
        }

        // Layer 2: Self-PID Exclusion (prevent tiling omniblackd internal windows)
        if metadata.pid == selfPID {
            return .exclude(reason: .selfProcess)
        }

        // Layer 3: System Agent Blacklist (12 macOS daemons + known daemon bundle IDs)
        if blacklistedOwnerNames.contains(metadata.ownerName) {
            return .exclude(reason: .systemAgent)
        }
        if let bid = bundleID, blacklistedBundleIDs.contains(bid) {
            return .exclude(reason: .systemAgent)
        }

        // Layer 4: Geometry & Alpha Sanity
        if metadata.bounds.width < minWidth || metadata.bounds.height < minHeight {
            return .exclude(reason: .degenerateGeometry)
        }
        if metadata.alpha < minAlpha {
            return .exclude(reason: .transparentAlpha)
        }

        // Layer 5: Bundle ID Exclusions (Floating)
        if let bid = bundleID, floatingBundleIDs.contains(bid) {
            return .float(reason: .bundleExcluded)
        }

        // Layer 6: Accessibility AXSubrole Inspection (Floating)
        if let subrole = axSubrole {
            if subrole == (kAXDialogSubrole as String) || subrole == (kAXSystemDialogSubrole as String) {
                return .float(reason: .axDialogOrSheet)
            }
            if subrole == (kAXFloatingWindowSubrole as String) {
                return .float(reason: .axFloatingWindow)
            }
        }
        if let role = axRole, role == (kAXSheetRole as String) {
            return .float(reason: .axDialogOrSheet)
        }

        // Passed all 6 layers: Accept as normal tiled window
        return .tile
    }

    public func evaluate(
        layer: Int32,
        ownerPID: pid_t,
        selfPID: pid_t? = nil,
        ownerName: String,
        bounds: CGRect,
        alpha: Double = 1.0,
        bundleID: String? = nil,
        subrole: String? = nil,
        role: String? = nil
    ) -> WindowFilterDecision {
        var copy = self
        if let sp = selfPID {
            copy.selfPID = sp
        }
        let meta = RawWindowMetadata(
            wid: 1,
            pid: ownerPID,
            layer: layer,
            bounds: bounds,
            ownerName: ownerName,
            title: nil,
            alpha: alpha,
            isOnscreen: true
        )
        return copy.evaluate(metadata: meta, bundleID: bundleID, axSubrole: subrole, axRole: role)
    }
}

// MARK: - WindowFilterEngine

public enum WindowFilterEngine {
    public static func evaluate(
        layer: Int32,
        ownerPID: pid_t,
        selfPID: pid_t = getpid(),
        ownerName: String,
        bounds: CGRect,
        alpha: Double = 1.0,
        bundleID: String? = nil,
        subrole: String? = nil,
        role: String? = nil
    ) -> WindowFilterDecision {
        let matrix = WindowFilterMatrix(selfPID: selfPID)
        return matrix.evaluate(
            layer: layer,
            ownerPID: ownerPID,
            selfPID: selfPID,
            ownerName: ownerName,
            bounds: bounds,
            alpha: alpha,
            bundleID: bundleID,
            subrole: subrole,
            role: role
        )
    }
}

// MARK: - ManagedWindow

public struct ManagedWindow: Sendable, Equatable, Identifiable {
    public var id: WindowID { info.id }
    public var info: WindowInfo
    public var bundleID: String?
    public var ownerName: String
    public var displayID: CGDirectDisplayID
    public var workspaceID: UInt64
    public var decision: WindowFilterDecision
    public var isFocused: Bool
    public var physicalSize: CGSize?
    public var physicalBounds: CGRect?

    public init(
        info: WindowInfo,
        bundleID: String? = nil,
        ownerName: String = "",
        displayID: CGDirectDisplayID = 0,
        workspaceID: UInt64 = 0,
        decision: WindowFilterDecision = .tile,
        isFocused: Bool = false,
        physicalSize: CGSize? = nil,
        physicalBounds: CGRect? = nil
    ) {
        self.info = info
        self.bundleID = bundleID
        self.ownerName = ownerName
        self.displayID = displayID
        self.workspaceID = workspaceID
        self.decision = decision
        self.isFocused = isFocused
        self.physicalSize = physicalSize ?? info.bounds.size
        self.physicalBounds = physicalBounds ?? info.bounds
    }
}

// MARK: - LayoutEngineType

/// Supported desktop layout engines.
public enum LayoutEngineType: String, Sendable, Hashable, Equatable, Codable {
    /// Hyprland-style binary space partitioning and spiral dwindle layout.
    case dwindle
    /// Niri-style infinite horizontal scrolling column ribbon layout.
    case ribbon
}

// =============================================================================
// MARK: - DyingWindowState
// =============================================================================

/// Tracks an unmapping window currently stepping through its exit physics animation.
public struct DyingWindowState: Sendable, Equatable {
    public let windowID: WindowID
    public let displayID: CGDirectDisplayID
    public let workspaceID: UInt64
    public let initialRect: CGRect
    public let targetRect: CGRect
    public let initialAlpha: Float
    public let targetAlpha: Float
    public let style: AnimationStyle
    public let physicalSize: CGSize?
    public let restingFrame: CGRect
    public let startTime: Double

    public init(
        windowID: WindowID,
        displayID: CGDirectDisplayID,
        workspaceID: UInt64,
        initialRect: CGRect,
        targetRect: CGRect,
        initialAlpha: Float,
        targetAlpha: Float,
        style: AnimationStyle,
        physicalSize: CGSize?,
        restingFrame: CGRect,
        startTime: Double = 0.0
    ) {
        self.windowID = windowID
        self.displayID = displayID
        self.workspaceID = workspaceID
        self.initialRect = initialRect
        self.targetRect = targetRect
        self.initialAlpha = initialAlpha
        self.targetAlpha = targetAlpha
        self.style = style
        self.physicalSize = physicalSize
        self.restingFrame = restingFrame
        self.startTime = startTime
    }
}

// =============================================================================
// MARK: - WindowGeometryCache
// =============================================================================

/// Thread-safe snapshot cache for window geometry, providing microsecond-level reads
/// to the 120Hz CompositorAnimationLoop without contending on LiveWindowManager.lock.
public final class WindowGeometryCache: @unchecked Sendable {
    private let lock = NSLock()
    private var boundsMap: [UInt32: CGRect] = [:]
    private var sizeMap: [UInt32: CGSize] = [:]
    private var activeTiledMap: [UInt32: CGRect] = [:]
    private var activeTiledByWorkspace: [UInt64: [UInt32: CGRect]] = [:]

    public init() {}

    /// Atomically publishes updated geometry state from LiveWindowManager.
    public func update(
        bounds: [UInt32: CGRect],
        sizes: [UInt32: CGSize],
        activeTiled: [UInt32: CGRect],
        byWorkspace: [UInt64: [UInt32: CGRect]]
    ) {
        lock.lock()
        boundsMap = bounds
        sizeMap = sizes
        activeTiledMap = activeTiled
        activeTiledByWorkspace = byWorkspace
        lock.unlock()
    }

    public func physicalBounds(for wid: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return boundsMap[wid]
    }

    public func physicalSize(for wid: UInt32) -> CGSize? {
        lock.lock()
        defer { lock.unlock() }
        return sizeMap[wid]
    }

    public func activeTiledFrames(for workspaceID: UInt64? = nil) -> [UInt32: CGRect] {
        lock.lock()
        defer { lock.unlock() }
        if let ws = workspaceID {
            return activeTiledByWorkspace[ws] ?? [:]
        }
        return activeTiledMap
    }
}

// MARK: - LiveWindowManager

/// Coordinates live window enumeration, 6-layer filtering, workspace-to-display routing,
/// and synchronization with DwindleLayoutEngine, NiriLayoutEngine, HyprlandPhysicsEngine,
/// and WindowServer transactions.
public final class LiveWindowManager: @unchecked Sendable {
    private let lock = NSRecursiveLock()

    /// Thread-safe lockless geometry snapshot cache for 120Hz compositor queries.
    public let geometryCache = WindowGeometryCache()

    // Subsystems
    public let engine: DwindleLayoutEngine
    public let niriEngine: NiriLayoutEngine
    public private(set) var activeLayoutType: LayoutEngineType
    public let preserveNativeWindowSizeInRibbon: Bool
    public let physicsEngine: HyprlandPhysicsEngine?
    public let spaceManager: SpaceManager
    public let connection: WindowServerConnection
    public var filterMatrix: WindowFilterMatrix

    // Feature 13, 14, 15 Subsystems
    public private(set) var dyingWindows: [WindowID: DyingWindowState] = [:]
    public let ruleV2Engine: WindowRuleV2Engine
    public let specialWorkspaceManager: SpecialWorkspaceManager
    public var defaultAnimationStyle: AnimationStyle
    public var onDyingWindowSettled: (@Sendable (WindowID) -> Void)?

    // IPC Push Event Stream Integration
    public weak var pushEventStream: IPCPushEventStream?
    public var onPushEvent: (@Sendable (PushEvent) -> Void)?

    public func notifyPushEvent(_ event: PushEvent) {
        pushEventStream?.broadcast(event)
        onPushEvent?(event)
    }

    /// Captures a complete snapshot of the compositor state for streaming subscribers.
    public func captureCompositorSnapshot() -> PushEventSnapshot {
        lock.lock()
        defer { lock.unlock() }

        var displays: [PushDisplayInfo] = []
        let areas = displayTilingAreas.isEmpty ? [0: CGRect(x: 0, y: 0, width: 1920, height: 1080)] : displayTilingAreas
        for (did, area) in areas {
            let ws = activeWorkspaces[did] ?? 1
            displays.append(PushDisplayInfo(
                id: did,
                name: "Display \(did)",
                bounds: PushRect(cgRect: area),
                activeWorkspace: ws,
                scale: 2.0
            ))
        }

        var workspaceMap: [UInt64: [UInt32]] = [:]
        for (wid, managed) in trackedWindows {
            workspaceMap[managed.workspaceID, default: []].append(wid)
        }
        var workspaces: [PushWorkspaceInfo] = []
        for (wsID, winIDs) in workspaceMap {
            let isSpecial = winIDs.contains { specialWorkspaceManager.isWindowInSpecialWorkspace($0) != nil }
            let layoutStr = (activeLayoutType == .ribbon) ? "ribbon" : "dwindle"
            let did = trackedWindows[winIDs.first ?? 0]?.displayID ?? 0
            workspaces.append(PushWorkspaceInfo(
                id: wsID,
                displayId: did,
                isSpecial: isSpecial,
                layout: layoutStr,
                windows: winIDs.sorted()
            ))
        }

        var windows: [PushWindowInfo] = []
        for (wid, managed) in trackedWindows {
            let isFloating = managed.decision.isFloating || engine.isFloating(windowID: wid)
            let isFullscreen = engine.tree(for: managed.workspaceID).root?.findNode(for: wid)?.isFullscreen ?? false
            let bounds = managed.physicalBounds ?? managed.info.bounds

            windows.append(PushWindowInfo(
                id: wid,
                pid: managed.info.owningPID,
                appId: managed.bundleID,
                title: managed.info.title,
                bounds: PushRect(cgRect: bounds),
                workspace: managed.workspaceID,
                isFocused: (wid == focusedWindowID),
                isFloating: isFloating,
                isFullscreen: isFullscreen
            ))
        }

        return PushEventSnapshot(
            displays: displays.sorted { $0.id < $1.id },
            workspaces: workspaces.sorted { $0.id < $1.id },
            windows: windows.sorted { $0.id < $1.id },
            focusedWindowId: focusedWindowID
        )
    }

    /// Checks if a space ID corresponds to a macOS 15+ native tile / split-view space (type 2).
    public func isNativeTileSpace(spaceID: UInt64) -> Bool {
        guard connection.connectionID > 0, spaceID > 0 else { return false }
        let spaceType = OmniBridge_GetSpaceType(connection.connectionID, spaceID)
        return spaceType == 2 // kSLSSpaceTypeSystemTile
    }

    // Tracked State
    private var trackedWindows: [WindowID: ManagedWindow] = [:]
    private var displayTilingAreas: [CGDirectDisplayID: CGRect] = [:]
    private var activeWorkspaces: [CGDirectDisplayID: UInt64] = [:]
    private var windowClassificationCache: [WindowID: WindowFilterDecision] = [:]
    public private(set) var focusedWindowID: WindowID?
    private var windowAlphas: [WindowID: Float] = [:]

    public func windowAlpha(for wid: WindowID) -> Float? {
        lock.lock()
        defer { lock.unlock() }
        return windowAlphas[wid]
    }

#if canImport(AppKit)
    @MainActor
    public private(set) var backdropPanels: [CGDirectDisplayID: SpecialWorkspaceBackdropPanel] = [:]

    @MainActor
    public func backdropPanel(for displayID: CGDirectDisplayID) -> SpecialWorkspaceBackdropPanel? {
        return backdropPanels[displayID]
    }

    @MainActor
    private func showBackdrop(displayID: CGDirectDisplayID, bounds: CGRect) {
        let panel: SpecialWorkspaceBackdropPanel
        if let existing = backdropPanels[displayID] {
            panel = existing
            panel.setFrame(bounds, display: true)
        } else {
            panel = SpecialWorkspaceBackdropPanel(frame: bounds, dimAlpha: 0.4)
            backdropPanels[displayID] = panel
        }
        panel.level = NSWindow.Level(Int(SpecialWorkspaceManager.backdropWindowLevel))
        panel.orderFrontRegardless()
    }

    @MainActor
    private func closeBackdrop(displayID: CGDirectDisplayID) {
        if let panel = backdropPanels[displayID] {
            panel.orderOut(nil)
        }
    }

    @MainActor
    private func migrateBackdrop(from fromDisplay: CGDirectDisplayID, to toDisplay: CGDirectDisplayID, bounds: CGRect) {
        if let panel = backdropPanels.removeValue(forKey: fromDisplay) {
            panel.setFrame(bounds, display: true)
            panel.level = NSWindow.Level(Int(SpecialWorkspaceManager.backdropWindowLevel))
            panel.orderFrontRegardless()
            backdropPanels[toDisplay] = panel
        } else {
            showBackdrop(displayID: toDisplay, bounds: bounds)
        }
    }

    @MainActor
    private func updateBackdropPanelGeometry(displayID: CGDirectDisplayID, bounds: CGRect) {
        if let panel = backdropPanels[displayID] {
            panel.setFrame(bounds, display: true)
        }
    }

    @MainActor
    private func cleanupDisconnectedBackdrops(activeDisplays: Set<CGDirectDisplayID>) {
        let disconnected = backdropPanels.keys.filter { !activeDisplays.contains($0) }
        for did in disconnected {
            if let panel = backdropPanels.removeValue(forKey: did) {
                panel.orderOut(nil)
            }
        }
    }
#endif

    private func syncBackdropPanelGeometry(displayID: CGDirectDisplayID, bounds: CGRect) {
#if canImport(AppKit)
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                updateBackdropPanelGeometry(displayID: displayID, bounds: bounds)
            }
        } else {
            Task { @MainActor [weak self] in
                self?.updateBackdropPanelGeometry(displayID: displayID, bounds: bounds)
            }
        }
#endif
    }

    // Configuration
    public var hasStatusBar: Bool
    public var statusBarHeight: CGFloat
    public var menuBarHeight: CGFloat

    // Callbacks
    public var onLayoutUpdated: (@Sendable ([WindowID: CGRect]) -> Void)?
    public var onFocusChanged: (@Sendable (WindowID, String?, String?) -> Void)?
    public var onWindowSettled: (@Sendable (WindowID) -> Void)?

    // Lifecycle
    public private(set) var isListening: Bool = false

    public var motionPolicySettings: MotionPolicy.Settings
    public var effectiveAnimationsEnabled: Bool {
        MotionPolicy.shouldAnimate(settings: motionPolicySettings)
    }

    // Pointer Warp & Focus-Follows-Mouse (Feature 42 / R8)
    public var warpCursorOnFocus: Bool
    public var focusFollowsMouse: Bool
    public var mouseFocusTrackingEnabled: Bool
    public private(set) var lastWarpTimestamp: TimeInterval = 0
    public var antiPingPongThreshold: TimeInterval = 0.050

    package func setLastWarpTimestampForTesting(_ ts: TimeInterval) {
        lock.lock()
        lastWarpTimestamp = ts
        lock.unlock()
    }

    // Shell Surfaces & Display Management (Features 39, 41 / R5, R7)
    public let layerShellManager: LayerShellManager
    public let displayConfigurationManager: DisplayConfigurationManager

    public init(
        engine: DwindleLayoutEngine = DwindleLayoutEngine(settings: .default),
        niriEngine: NiriLayoutEngine = NiriLayoutEngine(settings: .default),
        activeLayoutType: LayoutEngineType = .dwindle,
        preserveNativeWindowSizeInRibbon: Bool = false,
        physicsEngine: HyprlandPhysicsEngine? = nil,
        spaceManager: SpaceManager = SpaceManager(),
        connection: WindowServerConnection = WindowServerConnection.current,
        filterMatrix: WindowFilterMatrix = WindowFilterMatrix(),
        hasStatusBar: Bool = false,
        statusBarHeight: CGFloat = 32.0,
        menuBarHeight: CGFloat = 25.0,
        motionPolicySettings: MotionPolicy.Settings = MotionPolicy.Settings(),
        ruleV2Engine: WindowRuleV2Engine = WindowRuleV2Engine(),
        specialWorkspaceManager: SpecialWorkspaceManager = SpecialWorkspaceManager(),
        defaultAnimationStyle: AnimationStyle = .popin(minPercent: 0.87),
        warpCursorOnFocus: Bool = false,
        focusFollowsMouse: Bool = false,
        mouseFocusTrackingEnabled: Bool = false,
        antiPingPongThreshold: TimeInterval = 0.050,
        layerShellManager: LayerShellManager = LayerShellManager.shared,
        displayConfigurationManager: DisplayConfigurationManager = DisplayConfigurationManager.shared
    ) {
        self.engine = engine
        self.niriEngine = niriEngine
        self.activeLayoutType = activeLayoutType
        self.preserveNativeWindowSizeInRibbon = preserveNativeWindowSizeInRibbon
        self.physicsEngine = physicsEngine
        self.spaceManager = spaceManager
        self.connection = connection
        self.filterMatrix = filterMatrix
        self.hasStatusBar = hasStatusBar
        self.statusBarHeight = statusBarHeight
        self.menuBarHeight = menuBarHeight
        self.motionPolicySettings = motionPolicySettings
        self.ruleV2Engine = ruleV2Engine
        self.specialWorkspaceManager = specialWorkspaceManager
        self.defaultAnimationStyle = defaultAnimationStyle
        self.warpCursorOnFocus = warpCursorOnFocus
        self.focusFollowsMouse = focusFollowsMouse
        self.mouseFocusTrackingEnabled = mouseFocusTrackingEnabled
        self.antiPingPongThreshold = antiPingPongThreshold
        self.layerShellManager = layerShellManager
        self.displayConfigurationManager = displayConfigurationManager
        if preserveNativeWindowSizeInRibbon && niriEngine.settings.windowInset > 0 {
            self.niriEngine.settings.windowInset = 0
        }
    }

    /// Switches the active layout engine and re-lays out all displays.
    public func setLayoutType(_ type: LayoutEngineType) {
        lock.lock()
        self.activeLayoutType = type
        if type == .ribbon && preserveNativeWindowSizeInRibbon {
            refreshNativeRibbonSizes()
        }
        lock.unlock()
        applyLayoutToAllDisplays(animated: true)
    }

    /// Refreshes native client dimensions before solving a ribbon entered at runtime.
    /// The WindowServer presentation transform does not resize the client backing store.
    private func refreshNativeRibbonSizes() {
        guard preserveNativeWindowSizeInRibbon else { return }
        for wid in Array(trackedWindows.keys) {
            guard var managed = trackedWindows[wid], managed.decision.isTiled else { continue }
            let size = ribbonSizing(for: managed.info, preferredWidth: nil, preferredHeight: nil)
            guard let ribbon = niriEngine.ribbons[managed.workspaceID],
                let colIdx = ribbon.columns.firstIndex(where: { $0.windows.contains(where: { $0.id == managed.id }) }),
                let tileIdx = ribbon.columns[colIdx].windows.firstIndex(where: { $0.id == managed.id }) else {
                continue
            }
            if let width = size.width { ribbon.columns[colIdx].width = width }
            ribbon.columns[colIdx].windows[tileIdx].fixedHeight = size.height
            if case .fixed(let width) = size.width, let height = size.height {
                managed.physicalSize = CGSize(width: width, height: height)
                trackedWindows[wid] = managed
            }
        }
        publishGeometrySnapshot()
    }

    private func ribbonSizing(
        for window: WindowInfo,
        preferredWidth: ColumnWidth?,
        preferredHeight: CGFloat?
    ) -> (width: ColumnWidth?, height: CGFloat?) {
        guard preserveNativeWindowSizeInRibbon else {
            return (preferredWidth, preferredHeight)
        }

        var nativeBounds = CGRect.zero
        let nativeSize: CGSize
        if connection.connectionID > 0,
           OmniBridge_GetWindowBounds(connection.connectionID, window.id, &nativeBounds) == .success,
           nativeBounds.width > 0, nativeBounds.height > 0 {
            nativeSize = nativeBounds.size
        } else {
            nativeSize = window.bounds.size
        }
        guard nativeSize.width > 0, nativeSize.height > 0 else {
            return (preferredWidth, preferredHeight)
        }
        return (.fixed(nativeSize.width), nativeSize.height)
    }

    private func ribbonAnimationStyle(_ style: AnimationStyle) -> AnimationStyle {
        guard activeLayoutType == .ribbon && preserveNativeWindowSizeInRibbon else { return style }
        switch style {
        case .popin(_), .gnomed:
            return .slide(direction: .right)
        case .slide(_), .slideFade(_), .fade:
            return style
        }
    }

    private func runningApplication(processIdentifier pid: pid_t) -> NSRunningApplication? {
        guard !preserveNativeWindowSizeInRibbon else { return nil }
        return NSRunningApplication(processIdentifier: pid)
    }

    // MARK: - Screen Geometry & Workspace Mapping (Quartz Coordinates)

    /// Calculates usable screen rectangle in Quartz coordinates (top-left origin).
    public static func calculateUsableTilingArea(
        displayBounds: CGRect,
        hasStatusBar: Bool = false,
        statusBarHeight: CGFloat = 32.0,
        menuBarHeight: CGFloat = 25.0,
        displayID: CGDirectDisplayID? = nil,
        struts: ExclusiveStruts? = nil
    ) -> CGRect {
        var effectiveMB = menuBarHeight
        if let did = displayID, did > 0 {
            let dynamicMB = OmniBridge_GetDisplayMenubarHeight(did)
            if dynamicMB > 0 {
                effectiveMB = dynamicMB
            }
        }
        let topMargin: CGFloat = hasStatusBar ? statusBarHeight : effectiveMB

        var effectiveStruts = struts ?? ExclusiveStruts()
        if effectiveStruts.top < topMargin {
            effectiveStruts.top = topMargin
        }

        return LayerShellManager.usableArea(for: displayBounds, withStruts: effectiveStruts)
    }

    /// Recalculates usable tiling areas in Quartz coordinates for all active displays.
    public func refreshDisplayGeometries() {
        lock.lock()
        defer { lock.unlock() }

        var displayIDs = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        let displayStatus = preserveNativeWindowSizeInRibbon
            ? OmniBridge_GetPrivateDisplayList(16, &displayIDs, &count)
            : CGGetActiveDisplayList(16, &displayIDs, &count)
        if displayStatus == .success && count > 0 {
            var activeDisplays = Set<CGDirectDisplayID>()
            for i in 0..<Int(count) {
                let did = displayIDs[i]
                let bounds: CGRect
                if preserveNativeWindowSizeInRibbon {
                    var privateBounds = CGRect.zero
                    guard OmniBridge_GetPrivateDisplayBounds(did, &privateBounds) == .success else { continue }
                    bounds = privateBounds
                } else {
                    bounds = CGDisplayBounds(did)
                }
                guard bounds.width > 1, bounds.height > 1 else { continue }
                activeDisplays.insert(did)

                let dynamicMB = OmniBridge_GetDisplayMenubarHeight(did)
                let effectiveMB = dynamicMB > 0 ? dynamicMB : menuBarHeight
                let aggregatedStruts = layerShellManager.aggregateStruts(for: did)

                let usable = Self.calculateUsableTilingArea(
                    displayBounds: bounds,
                    hasStatusBar: hasStatusBar,
                    statusBarHeight: statusBarHeight,
                    menuBarHeight: effectiveMB,
                    displayID: did,
                    struts: aggregatedStruts
                )
                displayTilingAreas[did] = usable
                engine.setDisplayArea(usable, for: did)
                niriEngine.setDisplayArea(usable, for: did)
                syncBackdropPanelGeometry(displayID: did, bounds: usable)

                // Publish reserved screen real estate to WindowServer/Cocoa via MIG 30246
                if connection.connectionID > 0 {
                    let publishedStruts = aggregatedStruts.top > 0 ? aggregatedStruts : ExclusiveStruts(top: effectiveMB)
                    LayerShellManager.publishReservedScreenArea(
                        displayBounds: bounds,
                        struts: publishedStruts,
                        cid: connection.connectionID
                    )
                }
            }
            for did in specialWorkspaceManager.allActiveSpecialWorkspaces().keys where !activeDisplays.contains(did) {
                specialWorkspaceManager.handleDisplayDisconnected(did)
            }
#if canImport(AppKit)
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    cleanupDisconnectedBackdrops(activeDisplays: activeDisplays)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.cleanupDisconnectedBackdrops(activeDisplays: activeDisplays)
                }
            }
#endif
        } else {
            // Fallback for non-GUI / test environments
            let defaultBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
            let dynamicMB = OmniBridge_GetDisplayMenubarHeight(0)
            let effectiveMB = dynamicMB > 0 ? dynamicMB : menuBarHeight
            let aggregatedStruts = layerShellManager.aggregateStruts(for: 0)
            let usable = Self.calculateUsableTilingArea(
                displayBounds: defaultBounds,
                hasStatusBar: hasStatusBar,
                statusBarHeight: statusBarHeight,
                menuBarHeight: effectiveMB,
                displayID: 0,
                struts: aggregatedStruts
            )
            displayTilingAreas[0] = usable
            engine.setDisplayArea(usable, for: 0)
            niriEngine.setDisplayArea(usable, for: 0)
            syncBackdropPanelGeometry(displayID: 0, bounds: usable)
        }

        // Synchronize active workspace per display from SpaceManager if available
        if let displays = try? spaceManager.getDisplaySpaces() {
            for d in displays {
                let spaceID = d.activeSpaceID > 0 ? d.activeSpaceID : 1
                activeWorkspaces[d.id] = spaceID
                engine.setActiveWorkspace(spaceID, for: d.id)
                niriEngine.setActiveWorkspace(spaceID, for: d.id)
            }
        } else {
            // Default 1:1 workspace mapping
            for did in displayTilingAreas.keys {
                if activeWorkspaces[did] == nil {
                    activeWorkspaces[did] = UInt64(did)
                    engine.setActiveWorkspace(activeWorkspaces[did]!, for: did)
                    niriEngine.setActiveWorkspace(activeWorkspaces[did]!, for: did)
                }
            }
        }
    }

    /// Resolves the display ID enclosing a given Quartz screen point.
    public func displayID(for point: CGPoint) -> CGDirectDisplayID {
        lock.lock()
        defer { lock.unlock() }
        for (did, rect) in displayTilingAreas {
            if rect.contains(point) {
                return did
            }
        }
        return displayTilingAreas.keys.sorted().first ?? (preserveNativeWindowSizeInRibbon ? 0 : CGMainDisplayID())
    }

    /// Returns the active workspace ID for a given display.
    public func activeWorkspace(for displayID: CGDirectDisplayID) -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return activeWorkspaces[displayID] ?? 0
    }

    /// Sets explicit display area.
    public func setDisplayTilingArea(_ area: CGRect, for displayID: CGDirectDisplayID) {
        lock.lock()
        defer { lock.unlock() }
        displayTilingAreas[displayID] = area
        engine.setDisplayArea(area, for: displayID)
        niriEngine.setDisplayArea(area, for: displayID)
        syncBackdropPanelGeometry(displayID: displayID, bounds: area)
    }

    /// Sets explicit active workspace.
    public func setActiveWorkspace(_ workspaceID: UInt64, for displayID: CGDirectDisplayID) {
        lock.lock()
        defer { lock.unlock() }
        activeWorkspaces[displayID] = workspaceID
        engine.setActiveWorkspace(workspaceID, for: displayID)
        niriEngine.setActiveWorkspace(workspaceID, for: displayID)
    }

    // MARK: - Live Window Discovery & 6-Layer Filtering

    /// Discovers windows and evaluates them against the strict 6-layer filter matrix.
    /// If `rawList` is passed, evaluates that payload (useful for synthetic unit tests).
    public func discoverWindows(from rawList: [[String: Any]]? = nil) -> [ManagedWindow] {
        let list: [[String: Any]]
        if let passed = rawList {
            list = passed
        } else if let unmanaged = preserveNativeWindowSizeInRibbon
            ? OmniBridge_CopyPrivateOnScreenWindowDescriptions()
            : OmniBridge_CopyCleansedOnScreenWindowDescriptions() {
            let cfArray = unmanaged.takeRetainedValue()
            list = (cfArray as? [[String: Any]]) ?? []
        } else {
            lock.lock()
            let previous = Array(trackedWindows.values)
            lock.unlock()
            return preserveNativeWindowSizeInRibbon ? previous : []
        }

        var results: [ManagedWindow] = []
        results.reserveCapacity(list.count)

        for dict in list {
            guard let meta = RawWindowMetadata.from(dictionary: dict) else { continue }

            // Extract bundle ID if process is running
            let app = runningApplication(processIdentifier: meta.pid)
            lock.lock()
            let previous = trackedWindows[meta.wid]
            lock.unlock()
            let bundleID = app?.bundleIdentifier ?? (dict["kCFBundleIdentifier"] as? String) ?? previous?.bundleID

            // Check cached classification decision or evaluate
            var decision: WindowFilterDecision
            lock.lock()
            let cached = windowClassificationCache[meta.wid]
            lock.unlock()

            if let c = cached {
                decision = c
            } else {
                // Layer 1 to 5
                decision = filterMatrix.evaluate(metadata: meta, bundleID: bundleID)

                // Layer 6: If passes Layers 1-5 as tile, inspect WindowServer level and tags
                if decision == .tile {
                    decision = classifyWindowViaWindowServer(wid: meta.wid, owningPID: meta.pid, fallback: decision)
                    lock.lock()
                    windowClassificationCache[meta.wid] = decision
                    lock.unlock()
                }
            }

            guard decision.isManageable else { continue }

            let center = CGPoint(x: meta.bounds.midX, y: meta.bounds.midY)
            let did = preserveNativeWindowSizeInRibbon ? (previous?.displayID ?? displayID(for: center)) : displayID(for: center)
            let ws = preserveNativeWindowSizeInRibbon ? (previous?.workspaceID ?? activeWorkspace(for: did)) : activeWorkspace(for: did)

            let windowInfo = WindowInfo(
                id: meta.wid,
                owningPID: meta.pid,
                level: meta.layer,
                bounds: meta.bounds,
                title: meta.title ?? previous?.info.title
            )

            let managed = ManagedWindow(
                info: windowInfo,
                bundleID: bundleID,
                ownerName: meta.ownerName.isEmpty ? (previous?.ownerName ?? "") : meta.ownerName,
                displayID: did,
                workspaceID: ws,
                decision: decision,
                isFocused: false
            )
            results.append(managed)
        }

        return results
    }

    // MARK: - Window Classification (Pure WindowServer Level & Tags)

    /// Classifies a window by inspecting its WindowServer level, parent hierarchy, and tags.
    /// Completely replaces public AXUIElementCopyAttributeValue(kAXSubroleAttribute).
    private func classifyWindowViaWindowServer(
        wid: WindowID,
        owningPID: pid_t? = nil,
        fallback: WindowFilterDecision
    ) -> WindowFilterDecision {
        guard connection.connectionID > 0, wid > 0 else { return fallback }

        // Synthetic test window range: bypass WindowServer queries
        if wid >= 90000 {
            return fallback
        }

        // If an expected owning PID is provided, verify ownership before trusting live WindowServer levels.
        if let expectedPID = owningPID, expectedPID > 0 {
            var actualPID: pid_t = 0
            if OmniBridge_GetWindowPID(connection.connectionID, wid, &actualPID) {
                if actualPID != expectedPID {
                    return fallback
                }
            } else {
                return fallback
            }
        }

        // 1. Check Window Level via SkyLight SPI
        var level: Int32 = 0
        if OmniBridge_GetWindowLevel(connection.connectionID, wid, &level) == .success {
            if level == 3 {
                return .float(reason: .axFloatingWindow)
            } else if level != 0 {
                return .float(reason: .axDialogOrSheet)
            }
        }

        // 2. Query WindowServer tags and parent relationship via SLSWindowIterator
        var parentID: UInt32 = 0
        var tags: UInt64 = 0
        if OmniBridge_GetWindowTagsAndParent(connection.connectionID, wid, &tags, &parentID) {
            // Attached child window (sheet or popover) -> Float
            if parentID > 0 && parentID != wid {
                return .float(reason: .axDialogOrSheet)
            }

            // WindowServer Tags inspection
            if (tags & (1 << 11)) != 0 || (tags & (1 << 9)) != 0 {
                return .float(reason: .axDialogOrSheet)
            }
            if (tags & (1 << 3)) != 0 {
                return .float(reason: .axFloatingWindow)
            }
        }

        return .tile
    }

    // MARK: - Discovery & Initial Tiling

    /// Performs initial discovery and partitions all manageable on-screen windows.
    @discardableResult
    public func discoverAndTileInitialWindows(animated: Bool = false) -> Int {
        lock.lock()
        defer { lock.unlock() }

        refreshDisplayGeometries()
        let windows = discoverWindows()

        trackedWindows.removeAll()
        for w in windows {
            trackedWindows[w.id] = w
        }

        for w in windows {
            if w.decision.isTiled {
                let app = runningApplication(processIdentifier: w.info.owningPID)
                let ruleEffects = ruleV2Engine.evaluate(
                    appID: w.bundleID,
                    appName: app?.localizedName ?? w.ownerName,
                    title: w.info.title,
                    initialTitle: w.info.title,
                    isFloating: w.decision.isFloating,
                    isFullscreen: false,
                    workspace: nil,
                    tag: nil
                )
                windowAlphas[w.id] = ruleEffects.opacity ?? 1.0
                let fixedHeight = ruleEffects.size.flatMap { $0.height > 0 ? $0.height : nil }
                let colWidth: ColumnWidth?
                if let cw = ruleEffects.columnWidth {
                    colWidth = cw
                } else if let width = ruleEffects.size?.width, width > 0 {
                    colWidth = .fixed(width)
                } else {
                    colWidth = nil
                }
                engine.insert(window: w.info, target: nil, workspaceID: w.workspaceID)
                let ribbonSize = ribbonSizing(for: w.info, preferredWidth: colWidth, preferredHeight: fixedHeight)
                niriEngine.addWindow(windowID: w.id, to: w.workspaceID, startNewColumn: preserveNativeWindowSizeInRibbon, columnWidth: ribbonSize.width, fixedHeight: ribbonSize.height)
                if let cw = ribbonSize.width {
                    if let ribbon = niriEngine.ribbons[w.workspaceID] {
                        if let colIdx = ribbon.columns.firstIndex(where: { $0.windows.contains(where: { $0.id == w.id }) }) {
                            ribbon.columns[colIdx].width = cw
                        }
                    }
                }
            } else {
                engine.setFloating(windowID: w.id, isFloating: true)
                niriEngine.setFloating(windowID: w.id, isFloating: true)
            }
        }

        applyLayoutToAllDisplays(animated: animated)
        return windows.count
    }

    /// Synchronizes current tracked state with live WindowServer state.
    @discardableResult
    public func syncWithSystem(
        rawList: [[String: Any]]? = nil,
        animated: Bool = false
    ) throws -> [WindowID: CGRect] {
        lock.lock()
        defer { lock.unlock() }

        let hasConfiguredAreas = !displayTilingAreas.isEmpty
        if rawList == nil || !hasConfiguredAreas {
            refreshDisplayGeometries()
        }
        let liveWindows = discoverWindows(from: rawList)

        let previousTracked = trackedWindows
        var newTracked: [WindowID: ManagedWindow] = [:]
        for w in liveWindows {
            newTracked[w.id] = w
        }
        self.trackedWindows = newTracked

        // 1. Remove closed windows
        for (wid, managed) in previousTracked where newTracked[wid] == nil {
            engine.remove(windowID: wid, workspaceID: managed.workspaceID)
            niriEngine.removeWindow(windowID: wid, from: managed.workspaceID)
            windowClassificationCache.removeValue(forKey: wid)
        }

        // 2. Insert or update live windows
        for window in liveWindows {
            if window.decision.isTiled {
                let app = runningApplication(processIdentifier: window.info.owningPID)
                let ruleEffects = ruleV2Engine.evaluate(
                    appID: window.bundleID,
                    appName: app?.localizedName ?? window.ownerName,
                    title: window.info.title,
                    initialTitle: window.info.title,
                    isFloating: window.decision.isFloating,
                    isFullscreen: false,
                    workspace: nil,
                    tag: nil
                )
                windowAlphas[window.id] = ruleEffects.opacity ?? 1.0
                let fixedHeight = ruleEffects.size.flatMap { $0.height > 0 ? $0.height : nil }
                let colWidth: ColumnWidth?
                if let cw = ruleEffects.columnWidth {
                    colWidth = cw
                } else if let width = ruleEffects.size?.width, width > 0 {
                    colWidth = .fixed(width)
                } else {
                    colWidth = nil
                }
                engine.insert(window: window.info, target: nil, workspaceID: window.workspaceID)
                let ribbonSize = ribbonSizing(for: window.info, preferredWidth: colWidth, preferredHeight: fixedHeight)
                if previousTracked[window.id] == nil {
                    niriEngine.addWindow(windowID: window.id, to: window.workspaceID, startNewColumn: preserveNativeWindowSizeInRibbon, columnWidth: ribbonSize.width, fixedHeight: ribbonSize.height)
                }
                if let cw = ribbonSize.width {
                    if let ribbon = niriEngine.ribbons[window.workspaceID] {
                        if let colIdx = ribbon.columns.firstIndex(where: { $0.windows.contains(where: { $0.id == window.id }) }) {
                            ribbon.columns[colIdx].width = cw
                            if preserveNativeWindowSizeInRibbon,
                               let tileIdx = ribbon.columns[colIdx].windows.firstIndex(where: { $0.id == window.id }) {
                                ribbon.columns[colIdx].windows[tileIdx].fixedHeight = ribbonSize.height
                            }
                        }
                    }
                }
            } else {
                engine.setFloating(windowID: window.id, isFloating: true)
                niriEngine.setFloating(windowID: window.id, isFloating: true)
            }
        }

        // 3. Solve and apply layout
        return applyLayoutToAllDisplays(animated: animated)
    }

    /// Re-synchronizes all tracked windows with the live system and layout engines.
    @discardableResult
    public func resyncWindows(animated: Bool = false) throws -> [WindowID: CGRect] {
        try syncWithSystem(rawList: nil, animated: animated)
    }

    // MARK: - Discrete Lifecycle Event Handling

    public func handleWindowCreated(
        window: WindowInfo,
        target: WindowID? = nil,
        workspaceID: UInt64? = nil,
        animated: Bool = true,
        bundleID: String? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }

        // Cancel dying exit animation if window was dying and is re-created
        if dyingWindows[window.id] != nil {
            dyingWindows.removeValue(forKey: window.id)
            physicsEngine?.cancelAnimation(wid: window.id)
        }

        let center = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        let did = displayID(for: center)
        let ws = workspaceID ?? activeWorkspace(for: did)

        let raw = RawWindowMetadata(
            wid: window.id,
            pid: window.owningPID,
            layer: window.level,
            bounds: window.bounds,
            ownerName: "",
            title: window.title,
            alpha: 1.0,
            isOnscreen: true
        )

        let app = runningApplication(processIdentifier: window.owningPID)
        let resolvedBundleID = bundleID ?? app?.bundleIdentifier
        var decision = filterMatrix.evaluate(metadata: raw, bundleID: resolvedBundleID)
        if decision == .tile {
            decision = classifyWindowViaWindowServer(wid: window.id, owningPID: window.owningPID, fallback: decision)
        }

        // Evaluate Rules V2
        let ruleEffects = ruleV2Engine.evaluate(
            appID: resolvedBundleID,
            appName: app?.localizedName,
            title: window.title,
            initialTitle: window.title,
            isFloating: decision.isFloating,
            isFullscreen: false,
            workspace: nil,
            tag: nil
        )

        if ruleEffects.ignore == true {
            decision = .exclude(reason: .systemAgent)
        } else if let fl = ruleEffects.floating {
            decision = fl ? .float(reason: .userRequested) : .tile
        }

        guard decision.isManageable else { return }

        // Special workspace assignment
        if let targetWS = ruleEffects.workspace {
            let lowerWS = targetWS.lowercased()
            if lowerWS.hasPrefix("special:") || lowerWS.hasPrefix("special") {
                let norm = SpecialWorkspaceManager.normalizeName(targetWS)
                specialWorkspaceManager.addWindow(window.id, toSpecial: norm)
                if connection.isActive {
                    _ = try? connection.withTransaction(synchronous: false) { txn in
                        txn.setSystemLevel(wid: window.id, level: SpecialWorkspaceManager.floatingWindowLevel)
                    }
                }
            }
        }

        var managed = ManagedWindow(
            info: window,
            bundleID: resolvedBundleID,
            ownerName: app?.localizedName ?? "",
            displayID: did,
            workspaceID: ws,
            decision: decision,
            isFocused: true
        )

        trackedWindows[window.id] = managed
        windowClassificationCache[window.id] = decision

        if decision.isTiled {
            windowAlphas[window.id] = ruleEffects.opacity ?? 1.0
            engine.insert(window: window, target: target, workspaceID: ws)
            let fixedHeight = ruleEffects.size.flatMap { $0.height > 0 ? $0.height : nil }
            let colWidth: ColumnWidth?
            if let cw = ruleEffects.columnWidth {
                colWidth = cw
            } else if let width = ruleEffects.size?.width, width > 0 {
                colWidth = .fixed(width)
            } else {
                colWidth = nil
            }
            let ribbonSize = ribbonSizing(for: window, preferredWidth: colWidth, preferredHeight: fixedHeight)
            niriEngine.addWindow(windowID: window.id, to: ws, startNewColumn: preserveNativeWindowSizeInRibbon, columnWidth: ribbonSize.width, fixedHeight: ribbonSize.height)

            if let sr = ruleEffects.splitRatio {
                let tree = engine.tree(for: ws)
                if let node = tree.root?.findNode(for: window.id), let parent = node.parent {
                    parent.splitRatio = min(max(CGFloat(sr), 0.1), 1.9)
                }
            }
            if let cw = ribbonSize.width {
                if let ribbon = niriEngine.ribbons[ws] {
                    if let colIdx = ribbon.columns.firstIndex(where: { $0.windows.contains(where: { $0.id == window.id }) }) {
                        ribbon.columns[colIdx].width = cw
                    }
                }
            }

            let shouldAnimate = animated && effectiveAnimationsEnabled && (ruleEffects.noAnim != true)
            if shouldAnimate, let physics = physicsEngine, connection.isActive {
                let area = displayTilingAreas[did] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)
                let solved: [WindowID: CGRect] = {
                    switch activeLayoutType {
                    case .dwindle:
                        return engine.solve(workspaceID: ws, tilingArea: area)
                    case .ribbon:
                        return niriEngine.solve(workspaceID: ws, displayID: did)
                    }
                }()
                if let targetRect = solved[window.id] {
                    let style = ribbonAnimationStyle(ruleEffects.animationStyle ?? defaultAnimationStyle)
                    let geom = WindowAnimationGeometry.makeEntrance(
                        goalRect: targetRect,
                        displayBounds: area,
                        style: style,
                        targetAlpha: ruleEffects.opacity ?? 1.0
                    )

                    physics.animateWindow(
                        wid: window.id,
                        from: geom.initialRect,
                        to: geom.targetRect,
                        fromAlpha: geom.initialAlpha,
                        toAlpha: geom.targetAlpha
                    )
                }
            }
        } else {
            engine.setFloating(windowID: window.id, isFloating: true)
            niriEngine.setFloating(windowID: window.id, isFloating: true)

            var bounds = managed.physicalBounds ?? window.bounds
            if let s = ruleEffects.size {
                bounds = CGRect(origin: bounds.origin, size: s)
            }
            if let p = ruleEffects.position {
                bounds = CGRect(origin: p, size: bounds.size)
            }
            if ruleEffects.center == true {
                let area = displayTilingAreas[did] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)
                let cx = area.origin.x + (area.width - bounds.width) / 2.0
                let cy = area.origin.y + (area.height - bounds.height) / 2.0
                bounds = CGRect(x: cx, y: cy, width: bounds.width, height: bounds.height)
            }
            managed.physicalBounds = bounds
            trackedWindows[window.id] = managed
        }

        publishGeometrySnapshot()
        applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)

        if ruleEffects.noInitialFocus == true {
            // Suppress initial focus grab
        } else {
            let tree = engine.tree(for: managed.workspaceID)
            if let leaf = tree.root?.findNode(for: window.id), leaf.isTabbed, leaf.windowID != window.id {
                // Inactive tab update — do not steal focus or fire onFocusChanged
            } else {
                focusedWindowID = window.id
                onFocusChanged?(window.id, managed.ownerName, window.title)
            }
        }

        let pushWin = PushWindowInfo(
            id: window.id,
            pid: window.owningPID,
            appId: managed.bundleID,
            title: window.title,
            bounds: PushRect(cgRect: managed.physicalBounds ?? window.bounds),
            workspace: managed.workspaceID,
            isFocused: (window.id == focusedWindowID),
            isFloating: managed.decision.isFloating || engine.isFloating(windowID: window.id),
            isFullscreen: engine.tree(for: managed.workspaceID).root?.findNode(for: window.id)?.isFullscreen ?? false
        )
        notifyPushEvent(.windowCreated(pushWin))
    }

    public func handleWindowDestroyed(
        wid: WindowID,
        workspaceID: UInt64? = nil,
        animated: Bool = true
    ) {
        var replacementFocus: WindowID?
        lock.lock()
        defer {
            lock.unlock()
            if let replacementFocus {
                activateSelectedWindow(wid: replacementFocus)
            }
        }

        let managed = trackedWindows.removeValue(forKey: wid)
        windowClassificationCache.removeValue(forKey: wid)
        let wasFocused = focusedWindowID == wid
        if wasFocused {
            focusedWindowID = nil
        }
        notifyPushEvent(.windowDestroyed(windowID: wid))

        let ws = workspaceID ?? managed?.workspaceID ?? 0
        let did = managed?.displayID ?? 0

        // Handle special workspace membership
        if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
#if canImport(AppKit)
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    closeBackdrop(displayID: did)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.closeBackdrop(displayID: did)
                }
            }
#endif
            if let prevNormal = specialWorkspaceManager.previousNormalWindow(on: did) {
                handleWindowFocused(wid: prevNormal)
                specialWorkspaceManager.clearPreviousNormalWindow(on: did)
            }
        }

        // Remove from layout engines immediately so remaining windows retile smoothly
        engine.remove(windowID: wid, workspaceID: ws)
        niriEngine.removeWindow(windowID: wid, from: ws)
        if wasFocused && activeLayoutType == .ribbon,
           let nextID = niriEngine.ribbon(for: ws).activeWindowID,
           trackedWindows[nextID]?.decision.isTiled == true {
            replacementFocus = nextID
        }

        let shouldAnimate = animated && effectiveAnimationsEnabled && (physicsEngine != nil) && connection.isActive
        if shouldAnimate, let physics = physicsEngine, let managed = managed {
            let currentRect = currentVisualRect(for: wid) ?? managed.physicalBounds ?? managed.info.bounds
            let currentAlpha = physics.presentedAlpha(for: wid) ?? 1.0
            let area = displayTilingAreas[did] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)
            let style = ribbonAnimationStyle(defaultAnimationStyle)

            let geom = WindowAnimationGeometry.makeExit(
                currentRect: currentRect,
                displayBounds: area,
                currentAlpha: currentAlpha,
                style: style
            )

            let dyingState = DyingWindowState(
                windowID: wid,
                displayID: did,
                workspaceID: ws,
                initialRect: geom.initialRect,
                targetRect: geom.targetRect,
                initialAlpha: geom.initialAlpha,
                targetAlpha: geom.targetAlpha,
                style: style,
                physicalSize: managed.physicalSize ?? managed.info.bounds.size,
                restingFrame: currentRect
            )
            dyingWindows[wid] = dyingState
            publishGeometrySnapshot()

            let snapshot = HardwareSnapshotManager.shared.captureWindow(wid: wid, inRect: currentRect)
            if let img = snapshot {
                Task { @MainActor in
                    _ = HardwareSnapshotManager.shared.createGhost(wid: wid, frame: currentRect, image: img)
                }
            }

            physics.animateWindow(
                wid: wid,
                from: geom.initialRect,
                to: geom.targetRect,
                fromAlpha: geom.initialAlpha,
                toAlpha: geom.targetAlpha
            )

            physics.onSettle(wid: wid) { [weak self] settledWID in
                self?.handleDyingWindowSettled(wid: settledWID)
            }

            // Immediately apply layout to display so remaining windows retile smoothly
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
        } else {
            publishGeometrySnapshot()
            // Immediate unmapping without physics
            if connection.isActive {
                _ = try? connection.withTransaction(synchronous: false) { txn in
                    txn.order(wid: wid, mode: .out)
                    txn.clearLockedBounds(wid: wid)
                    txn.setAlpha(wid: wid, alpha: 0.0)
                }
            }
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
        }
    }

    public func handleWindowFocused(
        wid: WindowID,
        workspaceID: UInt64? = nil
    ) {
        lock.lock()
        guard let window = trackedWindows[wid] else {
            lock.unlock()
            return
        }
        let prevWID = focusedWindowID
        focusedWindowID = wid
        notifyPushEvent(.windowFocused(windowID: wid, prevWindowID: prevWID))

        let ws = workspaceID ?? window.workspaceID
        engine.tree(for: ws).focusedWindowID = wid
        niriEngine.focusWindow(windowID: wid, in: ws)

        var targetAlphas: [WindowID: Float] = [:]
        for (id, managed) in trackedWindows where managed.workspaceID == ws {
            if id == wid {
                let app = runningApplication(processIdentifier: managed.info.owningPID)
                let effects = ruleV2Engine.evaluate(
                    appID: managed.bundleID,
                    appName: app?.localizedName ?? managed.ownerName,
                    title: managed.info.title,
                    initialTitle: managed.info.title,
                    isFloating: managed.decision.isFloating,
                    isFullscreen: false,
                    workspace: nil,
                    tag: nil
                )
                let focusedAlpha = effects.opacity ?? 1.0
                targetAlphas[id] = focusedAlpha
                trackedWindows[id]?.isFocused = true
                windowAlphas[id] = focusedAlpha
            } else if managed.decision.isTiled {
                let app = runningApplication(processIdentifier: managed.info.owningPID)
                let effects = ruleV2Engine.evaluate(
                    appID: managed.bundleID,
                    appName: app?.localizedName ?? managed.ownerName,
                    title: managed.info.title,
                    initialTitle: managed.info.title,
                    isFloating: managed.decision.isFloating,
                    isFullscreen: false,
                    workspace: nil,
                    tag: nil
                )
                let inactiveAlpha = effects.inactiveOpacity ?? 0.80
                targetAlphas[id] = inactiveAlpha
                trackedWindows[id]?.isFocused = false
                windowAlphas[id] = inactiveAlpha
            }
        }
        let ownerName = window.ownerName
        let title = window.info.title
        lock.unlock()

        if connection.isActive, !targetAlphas.isEmpty {
            _ = try? connection.withTransaction(synchronous: false) { txn in
                for (w, a) in targetAlphas {
                    txn.setAlpha(wid: w, alpha: a)
                }
            }
        }

        onFocusChanged?(wid, ownerName, title)
    }

    /// Applies a focus change reported by WindowServer to the ribbon camera.
    /// Programmatic focus already performs its own layout pass.
    public func handleExternalWindowFocused(wid: UInt32) {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard focusedWindowID != wid, let managed = trackedWindows[wid] else { return nil }
            return (managed.displayID, managed.workspaceID)
        }()
        guard let (did, ws) = target else { return }
        handleWindowFocused(wid: wid, workspaceID: ws)
        if activeLayoutType == .ribbon {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: true)
        }
    }

    public func handleScreenParametersChanged(
        displayID: CGDirectDisplayID,
        newBounds: CGRect? = nil,
        animated: Bool = false
    ) {
        lock.lock()
        defer { lock.unlock() }

        if let explicit = newBounds {
            setDisplayTilingArea(explicit, for: displayID)
        } else {
            refreshDisplayGeometries()
        }
        let ws = activeWorkspace(for: displayID)
        applyLayoutToDisplay(displayID: displayID, workspaceID: ws, animated: animated)

        var displays: [PushDisplayInfo] = []
        for (did, area) in displayTilingAreas {
            displays.append(PushDisplayInfo(
                id: did,
                name: "Display \(did)",
                bounds: PushRect(cgRect: area),
                activeWorkspace: activeWorkspaces[did] ?? 1,
                scale: 2.0
            ))
        }
        notifyPushEvent(.displayChanged(displays: displays))
    }

    @discardableResult
    public func handleDirectionalMove(direction: Direction) -> WindowID? {
        let targetID: WindowID? = {
            lock.lock()
            defer { lock.unlock() }

            guard let focused = focusedWindowID else { return nil }
            let ws = trackedWindows[focused]?.workspaceID ?? 0

            if activeLayoutType == .ribbon {
                let rib = niriEngine.ribbon(for: ws)
                if let (colIdx, _) = rib.columnContaining(windowID: focused) {
                    switch direction {
                    case .left:
                        if colIdx > 0 {
                            niriEngine.focusColumn(index: colIdx - 1, in: ws)
                            return rib.activeWindowID
                        }
                    case .right:
                        if colIdx < rib.columns.count - 1 {
                            niriEngine.focusColumn(index: colIdx + 1, in: ws)
                            return rib.activeWindowID
                        }
                    case .up:
                        let col = rib.columns[colIdx]
                        if col.activeTileIndex > 0 {
                            rib.columns[colIdx].selectTile(index: col.activeTileIndex - 1)
                            return rib.activeWindowID
                        }
                    case .down:
                        let col = rib.columns[colIdx]
                        if col.activeTileIndex < col.windows.count - 1 {
                            rib.columns[colIdx].selectTile(index: col.activeTileIndex + 1)
                            return rib.activeWindowID
                        }
                    }
                }
            } else {
                if let next = engine.moveInDirection(windowID: focused, direction: direction, workspaceID: ws) {
                    return next
                }
            }
            return nil
        }()

        if let next = targetID {
            activateSelectedWindow(wid: next)
            return next
        }
        return nil
    }

    @discardableResult
    public func handleSwap(direction: Direction, animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }

            guard let focused = focusedWindowID else { return nil }
            let managed = trackedWindows[focused]
            let ws = managed?.workspaceID ?? 0
            let did = managed?.displayID ?? 0

            if activeLayoutType == .ribbon {
                if direction == .up || direction == .down {
                    if niriEngine.moveWindow(windowID: focused, direction: direction, in: ws) {
                        return (did, ws)
                    }
                } else {
                    if niriEngine.swapWindowInPlace(windowID: focused, direction: direction, in: ws) {
                        return (did, ws)
                    }
                }
                return nil
            } else {
                let tree = engine.tree(for: ws)
                if tree.swapInDirection(windowID: focused, direction: direction) {
                    return (did, ws)
                }
                return nil
            }
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    @discardableResult
    public func handleSwap(targetID: WindowID, animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }

            // Explicit-ID swapping currently belongs to Dwindle's tree model.
            // Returning success in ribbon mode would leave the ribbon unchanged.
            guard activeLayoutType != .ribbon else { return nil }

            guard let focused = focusedWindowID, targetID != focused else { return nil }
            guard let managedFocused = trackedWindows[focused], let managedTarget = trackedWindows[targetID] else { return nil }
            guard managedFocused.workspaceID == managedTarget.workspaceID else { return nil }
            let ws = managedFocused.workspaceID
            let did = managedFocused.displayID

            let tree = engine.tree(for: ws)
            if tree.swap(windowA: focused, windowB: targetID) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    @discardableResult
    public func handleMoveWindow(direction: Direction, animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }

            guard let focused = focusedWindowID else { return nil }
            let managed = trackedWindows[focused]
            let ws = managed?.workspaceID ?? 0
            let did = managed?.displayID ?? 0

            if activeLayoutType == .ribbon {
                let moved: Bool
                if direction == .left || direction == .right {
                    _ = niriEngine.focusWindow(windowID: focused, in: ws)
                    moved = niriEngine.moveColumn(direction: direction, workspaceID: ws)
                } else {
                    moved = niriEngine.moveWindow(windowID: focused, direction: direction, in: ws)
                }
                if moved {
                    return (did, ws)
                }
            } else {
                let tree = engine.tree(for: ws)
                if tree.moveWindowInDirection(windowID: focused, direction: direction) {
                    return (did, ws)
                }
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    @discardableResult
    public func handleGroupInDirection(direction: Direction, animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }

            guard let focused = focusedWindowID else { return nil }
            let managed = trackedWindows[focused]
            let ws = managed?.workspaceID ?? 0
            let did = managed?.displayID ?? 0

            let tree = engine.tree(for: ws)
            if tree.groupInDirection(windowID: focused, direction: direction) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    @discardableResult
    public func handleGroupIntoTab(
        windowID: WindowID,
        targetID: WindowID,
        animated: Bool = true
    ) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }

            guard windowID != targetID else { return nil }
            let ws = trackedWindows[targetID]?.workspaceID ?? trackedWindows[windowID]?.workspaceID ?? 0
            let did = trackedWindows[targetID]?.displayID ?? trackedWindows[windowID]?.displayID ?? (displayTilingAreas.keys.first ?? 0)

            let tree = engine.tree(for: ws)
            if tree.groupIntoTab(windowID: windowID, targetID: targetID) {
                if var movedManaged = trackedWindows[windowID] {
                    movedManaged.workspaceID = ws
                    movedManaged.displayID = did
                    trackedWindows[windowID] = movedManaged
                }
                focusedWindowID = windowID
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            lock.lock()
            let name = trackedWindows[windowID]?.ownerName
            let title = trackedWindows[windowID]?.info.title
            lock.unlock()
            onFocusChanged?(windowID, name, title)
            return true
        }
        return false
    }

    @discardableResult
    public func handleUngroup(windowID: WindowID? = nil, animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }

            guard let targetWID = windowID ?? focusedWindowID else { return nil }
            let managed = trackedWindows[targetWID]
            let ws = managed?.workspaceID ?? 0
            let did = managed?.displayID ?? 0

            let tree = engine.tree(for: ws)
            if tree.ungroup(windowID: targetWID) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    @discardableResult
    public func handleCycleTab(forward: Bool = true, animated: Bool = true) -> WindowID? {
        let target: WindowID? = {
            lock.lock()
            defer { lock.unlock() }

            guard let focused = focusedWindowID else { return nil }
            let ws = trackedWindows[focused]?.workspaceID ?? 0

            let tree = engine.tree(for: ws)
            if let newActiveID = tree.cycleTab(windowID: focused, forward: forward) {
                return newActiveID
            }
            return nil
        }()

        if let activeID = target {
            activateSelectedWindow(wid: activeID)
            return activeID
        }
        return nil
    }

    @discardableResult
    public func handleSelectTab(index: Int, animated: Bool = true) -> WindowID? {
        let target: WindowID? = {
            lock.lock()
            defer { lock.unlock() }

            guard let focused = focusedWindowID else { return nil }
            let ws = trackedWindows[focused]?.workspaceID ?? 0

            let tree = engine.tree(for: ws)
            if let newActiveID = tree.selectTab(windowID: focused, index: index) {
                return newActiveID
            }
            return nil
        }()

        if let activeID = target {
            activateSelectedWindow(wid: activeID)
            return activeID
        }
        return nil
    }

    @discardableResult
    public func handleSelectTab(
        windowID: WindowID,
        targetWindowID: WindowID,
        animated: Bool = true
    ) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }

            let ws = trackedWindows[windowID]?.workspaceID ?? trackedWindows[targetWindowID]?.workspaceID ?? 0
            let did = trackedWindows[windowID]?.displayID ?? trackedWindows[targetWindowID]?.displayID ?? (displayTilingAreas.keys.first ?? 0)

            let tree = engine.tree(for: ws)
            if tree.selectTab(windowID: windowID, targetWindowID: targetWindowID) {
                focusedWindowID = targetWindowID
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            lock.lock()
            let name = trackedWindows[targetWindowID]?.ownerName
            let title = trackedWindows[targetWindowID]?.info.title
            let pid = trackedWindows[targetWindowID]?.info.owningPID ?? 0
            lock.unlock()

            activateProcessAndWindow(pid: pid, wid: targetWindowID, spaceID: ws)

            onFocusChanged?(targetWindowID, name, title)
            return true
        }
        return false
    }

    @discardableResult
    public func toggleFullscreen(windowID: WindowID? = nil, animated: Bool = true) -> Bool {
        let result: (CGDirectDisplayID, UInt64, Bool)? = {
            lock.lock()
            defer { lock.unlock() }

            let targetID = windowID ?? focusedWindowID
            guard let wid = targetID else { return nil }
            let managed = trackedWindows[wid]
            let ws = managed?.workspaceID ?? 0
            let did = managed?.displayID ?? 0

            let tree = engine.tree(for: ws)
            let isFull = tree.toggleFullscreen(windowID: wid)
            return (did, ws, isFull)
        }()

        if let (did, ws, isFull) = result {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return isFull
        }
        return false
    }

    @discardableResult
    public func toggleFloating(windowID: WindowID? = nil, animated: Bool = true) -> Bool {
        let result: (CGDirectDisplayID, UInt64, Bool, WindowID)? = {
            lock.lock()
            defer { lock.unlock() }

            let targetID = windowID ?? focusedWindowID
            guard let wid = targetID else { return nil }
            let managed = trackedWindows[wid]
            let ws = managed?.workspaceID ?? 0
            let did = managed?.displayID ?? 0

            let wasFloating = engine.isFloating(windowID: wid)
            let newFloating = !wasFloating

            if newFloating {
                engine.tree(for: ws).remove(windowID: wid)
                engine.setFloating(windowID: wid, isFloating: true)
            } else {
                engine.setFloating(windowID: wid, isFloating: false)
                if let m = managed {
                    engine.insert(window: m.info, target: nil, workspaceID: ws)
                }
            }
            return (did, ws, newFloating, wid)
        }()

        if let (did, ws, isFloat, wid) = result {
            if isFloat && connection.isActive {
                _ = try? connection.withTransaction(synchronous: false) { txn in
                    txn.setTransform(wid: wid, transform: .identity)
                }
            }
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return isFloat
        }
        return false
    }

    public func resetSplits(workspaceID: UInt64? = nil, animated: Bool = true) {
        let (ws, did): (UInt64, CGDirectDisplayID) = {
            lock.lock()
            defer { lock.unlock() }

            let ws = workspaceID ?? 0
            let did = displayTilingAreas.keys.first ?? 0
            let tree = engine.tree(for: ws)
            func resetNode(_ node: DwindleNode?) {
                guard let n = node else { return }
                n.splitRatio = 1.0
                resetNode(n.firstChild)
                resetNode(n.secondChild)
            }
            resetNode(tree.root)
            return (ws, did)
        }()

        applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
    }

    // MARK: - Physical Window Repositioning (Pure WindowServer SPI)

    /// Positions and sizes an on-screen application window directly through WindowServer SPIs
    /// under Universal Ownership. Completely eliminates public Accessibility (AXUIElement) IPC.
    private func applyWindowServerGeometry(wid: WindowID, targetBounds: CGRect) {
        guard wid > 0 else { return }

        // 1. Move window origin and its movement group (e.g. attached hardware border) in WindowServer
        if connection.connectionID > 0 {
            _ = OmniBridge_MoveWindowWithGroup(connection.connectionID, wid, targetBounds.origin)
        }

        // 2. Query physical bounds via restricted WindowServer SPI to detect minimum size enforcement
        var actualBounds = CGRect.zero
        let status = OmniBridge_GetWindowBounds(connection.connectionID, wid, &actualBounds)
        let physSize: CGSize
        if status == .success && actualBounds.width > 0 && actualBounds.height > 0 {
            physSize = actualBounds.size
        } else {
            lock.lock()
            physSize = trackedWindows[wid]?.physicalSize ?? trackedWindows[wid]?.info.bounds.size ?? targetBounds.size
            lock.unlock()
        }

        let targetPID: pid_t
        let currentSize: CGSize
        lock.lock()
        if var managed = trackedWindows[wid] {
            managed.physicalSize = physSize
            trackedWindows[wid] = managed
        }
        targetPID = trackedWindows[wid]?.info.pid ?? 0
        currentSize = trackedWindows[wid]?.physicalSize ?? trackedWindows[wid]?.info.bounds.size ?? physSize
        lock.unlock()
        engine.setPhysicalSize(windowID: wid, size: physSize)

        // 3. Trigger native client view layout negotiation when target size differs from current size
        // Satisfies 01_NATIVE_COMPATIBILITY_CONTRACT.md §7
        if targetPID > 0 && (abs(targetBounds.width - currentSize.width) > 0.5 || abs(targetBounds.height - currentSize.height) > 0.5) {
            ClientResizePipeline.shared.resizeAsyncFireAndForget(
                pid: targetPID,
                windowID: wid,
                targetSize: targetBounds.size
            )
        }
    }

    /// Physically positions and resizes an on-screen application window via WindowServer SPIs.
    /// Preserved for backwards compatibility with direct test callers.
    public func applyPhysicalFrame(wid: WindowID, pid: pid_t? = nil, targetBounds: CGRect) {
        applyWindowServerGeometry(wid: wid, targetBounds: targetBounds)

        lock.lock()
        if var managed = trackedWindows[wid] {
            managed.physicalBounds = targetBounds
            trackedWindows[wid] = managed
        }
        publishGeometrySnapshot()
        lock.unlock()

        if connection.isActive {
            let physSize = physicalSize(for: wid) ?? targetBounds.size
            _ = try? connection.withTransaction(synchronous: false) { txn in
                txn.setRestingFrame(wid: wid, frame: targetBounds, physicalSize: physSize, semantics: .relativeToFrame)
                txn.setAlpha(wid: wid, alpha: 1.0)
            }
        }
    }

    /// Publishes an immutable geometry snapshot to geometryCache.
    /// MUST be called with lock held or right after updating tracked/dying windows.
    public func publishGeometrySnapshot() {
        var bounds: [UInt32: CGRect] = [:]
        var sizes: [UInt32: CGSize] = [:]
        var activeTiled: [UInt32: CGRect] = [:]
        var byWorkspace: [UInt64: [UInt32: CGRect]] = [:]

        for (wid, m) in trackedWindows {
            let b = m.physicalBounds ?? m.info.bounds
            let s = m.physicalSize ?? m.info.bounds.size
            bounds[wid] = b
            sizes[wid] = s
            if m.decision.isTiled {
                activeTiled[wid] = b
                byWorkspace[m.workspaceID, default: [:]][wid] = b
            }
        }
        for (wid, d) in dyingWindows {
            bounds[wid] = d.restingFrame
            sizes[wid] = d.physicalSize ?? d.restingFrame.size
        }
        geometryCache.update(bounds: bounds, sizes: sizes, activeTiled: activeTiled, byWorkspace: byWorkspace)
    }

    /// Returns the active presented screen rect of a window:
    /// 1. If currently animating in physicsEngine, returns the in-flight presentedRect.
    /// 2. Otherwise returns the tracked physicalBounds or info.bounds.
    public func currentVisualRect(for wid: WindowID) -> CGRect? {
        if let presented = physicsEngine?.presentedRect(for: wid) {
            return presented
        }
        if let cached = geometryCache.physicalBounds(for: wid) {
            return cached
        }
        lock.lock()
        defer { lock.unlock() }
        return trackedWindows[wid]?.physicalBounds ?? trackedWindows[wid]?.info.bounds
    }

    /// Returns the physical/resting bounds of a managed window.
    public func physicalBounds(for wid: WindowID) -> CGRect? {
        if let cached = geometryCache.physicalBounds(for: wid) {
            return cached
        }
        lock.lock()
        defer { lock.unlock() }
        return trackedWindows[wid]?.physicalBounds ?? trackedWindows[wid]?.info.bounds ?? dyingWindows[wid]?.restingFrame
    }

    /// Returns current resting frames for all tracked tiled windows on a workspace (or active workspace).
    public func activeTiledWindowFrames(for workspaceID: UInt64? = nil) -> [WindowID: CGRect] {
        let cached = geometryCache.activeTiledFrames(for: workspaceID)
        if !cached.isEmpty {
            return cached
        }
        lock.lock()
        defer { lock.unlock() }
        let ws = workspaceID ?? activeWorkspace(for: displayTilingAreas.keys.first ?? 0)
        var result: [WindowID: CGRect] = [:]
        for (wid, managed) in trackedWindows where managed.workspaceID == ws && managed.decision.isTiled {
            result[wid] = managed.physicalBounds ?? managed.info.bounds
        }
        return result
    }

    /// Finalizes an unmapping dying window: orders it out atomically and purges from dyingWindows.
    public func handleDyingWindowSettled(wid: WindowID) {
        lock.lock()
        let dying = dyingWindows.removeValue(forKey: wid)
        publishGeometrySnapshot()
        lock.unlock()

        Task { @MainActor in
            HardwareSnapshotManager.shared.destroyGhost(for: wid)
        }

        guard dying != nil else { return }

        if connection.isActive {
            _ = try? connection.withTransaction(synchronous: false) { txn in
                txn.order(wid: wid, mode: .out)
                txn.clearLockedBounds(wid: wid)
                txn.setAlpha(wid: wid, alpha: 0.0)
            }
        }
        onDyingWindowSettled?(wid)
    }

    /// Finalizes a settled window: commits resting transform and locked bounds atomically.
    private func handleWindowSettled(wid: WindowID, restingFrame: CGRect) {
        if connection.isActive {
            let physSize = self.physicalSize(for: wid) ?? restingFrame.size
            _ = try? connection.withTransaction(synchronous: false) { txn in
                txn.setRestingFrame(
                    wid: wid,
                    frame: restingFrame,
                    physicalSize: physSize,
                    semantics: .relativeToFrame
                )
                txn.setAlpha(wid: wid, alpha: 1.0)
            }
            OmniBridge_MoveWindowWithGroup(connection.connectionID, wid, restingFrame.origin)
        }
        lock.lock()
        if var managed = trackedWindows[wid] {
            managed.physicalBounds = restingFrame
            trackedWindows[wid] = managed
        }
        publishGeometrySnapshot()
        lock.unlock()
        onWindowSettled?(wid)
    }

    // MARK: - Layout Application & VBlank Transaction Batching

    @discardableResult
    public func applyLayoutToDisplay(
        displayID: CGDirectDisplayID,
        workspaceID: UInt64,
        animated: Bool
    ) -> Bool {
        _ = applyLayoutToDisplayWithSolved(displayID: displayID, workspaceID: workspaceID, animated: animated)
        return true
    }

    @discardableResult
    private func applyLayoutToDisplayWithSolved(
        displayID: CGDirectDisplayID,
        workspaceID: UInt64,
        animated: Bool
    ) -> [WindowID: CGRect] {
        let (solved, toPosition, tabGroups): (
            [WindowID: CGRect],
            [(WindowID, pid_t, CGRect)],
            [(activeID: WindowID?, allIDs: [WindowID])]
        ) = {
            lock.lock()
            defer { lock.unlock() }

            let area = displayTilingAreas[displayID] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)
            let solved: [WindowID: CGRect]
            if isNativeTileSpace(spaceID: workspaceID) {
                // Bypass tiling calculations on native macOS 15+ tile spaces to prevent layout contention
                solved = [:]
            } else {
                switch activeLayoutType {
                case .dwindle:
                    solved = engine.solve(workspaceID: workspaceID, tilingArea: area)
                case .ribbon:
                    solved = niriEngine.solve(workspaceID: workspaceID, displayID: displayID)
                }
            }

            var toPos: [(WindowID, pid_t, CGRect)] = []
            for (wid, rect) in solved {
                if let managed = trackedWindows[wid], managed.decision.isTiled {
                    toPos.append((wid, managed.info.owningPID, rect))
                }
            }

            var groups: [(activeID: WindowID?, allIDs: [WindowID])] = []
            switch activeLayoutType {
            case .dwindle:
                let currentTree = engine.tree(for: workspaceID)
                let leaves = currentTree.root?.collectLeaves() ?? []
                for leaf in leaves where leaf.isTabbed {
                    groups.append((activeID: leaf.windowID, allIDs: leaf.tabbedWindowIDs))
                }
            case .ribbon:
                let rib = niriEngine.ribbon(for: workspaceID)
                for col in rib.columns where col.displayMode == .tabbed {
                    groups.append((activeID: col.activeWindowID, allIDs: col.windows.map(\.id)))
                }
            }

            onLayoutUpdated?(solved)
            return (solved, toPos, groups)
        }()

        for (wid, rect) in solved {
            notifyPushEvent(.windowGeometry(windowID: wid, bounds: rect, isAnimating: animated))
        }

        guard !toPosition.isEmpty || !tabGroups.isEmpty else { return solved }

        if animated && effectiveAnimationsEnabled, let physics = physicsEngine, connection.isActive {
            // Apply tab container visibility and Z-ordering if any tab groups are present
            if !tabGroups.isEmpty {
                _ = try? connection.withTransaction(synchronous: false) { txn in
                    for group in tabGroups {
                        let activeID = group.activeID
                        for tabWID in group.allIDs {
                            if tabWID == activeID {
                                txn.setAlpha(wid: tabWID, alpha: 1.0)
                                txn.order(wid: tabWID, mode: .above, relativeTo: 0)
                            } else {
                                txn.setAlpha(wid: tabWID, alpha: 0.0)
                                if let active = activeID {
                                    txn.order(wid: tabWID, mode: .below, relativeTo: active)
                                }
                            }
                        }
                    }
                }
            }

            // Keep physical window frames steady at their current resting bounds during animation.
            // Register physics springs smoothly from current visual position to target rect.
            for (wid, _, targetRect) in toPosition {
                let currentRect = self.currentVisualRect(for: wid) ?? self.physicalBounds(for: wid) ?? targetRect
                if currentRect != targetRect {
                    physics.animateWindow(wid: wid, from: currentRect, to: targetRect)
                    physics.onSettle(wid: wid) { [weak self] settledWID in
                        self?.handleWindowSettled(wid: settledWID, restingFrame: targetRect)
                    }
                } else {
                    // Window is already at target: commit resting frame directly
                    let physSize = self.physicalSize(for: wid) ?? targetRect.size
                    _ = try? connection.withTransaction(synchronous: false) { txn in
                        txn.setRestingFrame(
                            wid: wid,
                            frame: targetRect,
                            physicalSize: physSize,
                            semantics: .relativeToFrame
                        )
                        txn.setAlpha(wid: wid, alpha: 1.0)
                    }
                    lock.lock()
                    if var managed = trackedWindows[wid] {
                        managed.physicalBounds = targetRect
                        trackedWindows[wid] = managed
                    }
                    publishGeometrySnapshot()
                    lock.unlock()
                }
            }

        } else {
            // =================================================================
            // IMMEDIATE / NON-ANIMATED COMMIT
            // =================================================================
            for (wid, _, targetRect) in toPosition {
                applyWindowServerGeometry(wid: wid, targetBounds: targetRect)
            }

            lock.lock()
            for (wid, _, targetRect) in toPosition {
                if var managed = trackedWindows[wid] {
                    managed.physicalBounds = targetRect
                    trackedWindows[wid] = managed
                }
            }
            publishGeometrySnapshot()
            lock.unlock()

            if connection.isActive {
                _ = try? connection.withTransaction(synchronous: false) { [self] txn in
                    for (wid, _, targetRect) in toPosition {
                        let physSize = self.physicalSize(for: wid) ?? targetRect.size
                        txn.setRestingFrame(
                            wid: wid,
                            frame: targetRect,
                            physicalSize: physSize,
                            semantics: .relativeToFrame
                        )
                        txn.setAlpha(wid: wid, alpha: 1.0)
                    }

                    for group in tabGroups {
                        let activeID = group.activeID
                        for tabWID in group.allIDs {
                            if tabWID == activeID {
                                txn.setAlpha(wid: tabWID, alpha: 1.0)
                                txn.order(wid: tabWID, mode: .above, relativeTo: 0)
                            } else {
                                txn.setAlpha(wid: tabWID, alpha: 0.0)
                                if let active = activeID {
                                    txn.order(wid: tabWID, mode: .below, relativeTo: active)
                                }
                            }
                        }
                    }
                }
            }
        }

        return solved
    }

    /// Atomically commits resting transforms and locked bounds for all managed tiled windows
    /// across all displays, establishing a clean resting baseline. Cancels pending animations.
    ///
    /// - Parameter clearBounds: If true (e.g. during daemon shutdown), clears locked bounds
    ///   so applications can be moved freely by the standard macOS WindowServer / Dock.
    public func commitRestingGeometry(clearBounds: Bool = false) {
        lock.lock()
        let windowsToCommit: [(WindowID, CGRect, CGSize)] = trackedWindows.compactMap { (wid, managed) -> (WindowID, CGRect, CGSize)? in
            guard managed.decision.isTiled else { return nil }
            let frame = managed.physicalBounds ?? managed.info.bounds
            let physSize = managed.physicalSize ?? frame.size
            return (wid, frame, physSize)
        }
        lock.unlock()

        // Cancel any pending animations in physicsEngine
        if let physics = physicsEngine {
            for (wid, _, _) in windowsToCommit {
                _ = physics.cancelAnimation(wid: wid)
            }
        }

        guard connection.isActive, !windowsToCommit.isEmpty else { return }

        _ = try? connection.withTransaction(synchronous: true) { txn in
            for (wid, frame, physSize) in windowsToCommit {
                if clearBounds {
                    txn.clearLockedBounds(wid: wid)
                    // Reset to resting transform so contents display without offset
                    let restingTx = WindowVisualTransform.restingTransform(
                        forPhysicalRect: frame,
                        physicalSize: physSize,
                        semantics: .relativeToFrame
                    )
                    txn.setTransform(wid: wid, transform: restingTx)
                    txn.setAlpha(wid: wid, alpha: 1.0)
                } else {
                    txn.setRestingFrame(
                        wid: wid,
                        frame: frame,
                        physicalSize: physSize,
                        semantics: .relativeToFrame
                    )
                    txn.setAlpha(wid: wid, alpha: 1.0)
                }
            }
        }
    }

    @discardableResult
    private func applyLayoutToAllDisplays(animated: Bool) -> [WindowID: CGRect] {
        let displays: [CGDirectDisplayID: CGRect] = {
            lock.lock()
            defer { lock.unlock() }
            return displayTilingAreas
        }()

        var combined: [WindowID: CGRect] = [:]
        for (did, _) in displays {
            let ws = activeWorkspace(for: did)
            let solved = applyLayoutToDisplayWithSolved(displayID: did, workspaceID: ws, animated: animated)
            for (k, v) in solved {
                combined[k] = v
            }
        }
        return combined
    }

    // MARK: - State Inspection

    public var managedWindowCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return trackedWindows.count
    }

    public func isTracked(windowID: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return trackedWindows[windowID] != nil
    }

    public func managedWindow(for id: WindowID) -> ManagedWindow? {
        lock.lock()
        defer { lock.unlock() }
        return trackedWindows[id]
    }

    public func physicalSize(for id: WindowID) -> CGSize? {
        if let cached = geometryCache.physicalSize(for: id) {
            return cached
        }
        lock.lock()
        defer { lock.unlock() }
        return trackedWindows[id]?.physicalSize ?? trackedWindows[id]?.info.bounds.size ?? dyingWindows[id]?.physicalSize ?? engine.physicalSize(for: id)
    }

    public func handleWindowFocused(windowID: WindowID) {
        handleWindowFocused(wid: windowID)
    }

    public var currentFocusedWindowID: WindowID? {
        lock.lock()
        defer { lock.unlock() }
        return focusedWindowID
    }

    public func getAllDisplayTilingAreas() -> [CGDirectDisplayID: CGRect] {
        lock.lock()
        defer { lock.unlock() }
        return displayTilingAreas
    }

    public func getAllActiveWorkspaces() -> [CGDirectDisplayID: UInt64] {
        lock.lock()
        defer { lock.unlock() }
        return activeWorkspaces
    }

    public func getAllFloatingWindowIDs() -> [WindowID] {
        lock.lock()
        defer { lock.unlock() }
        return trackedWindows.values.compactMap { m in
            if m.decision.isFloating || engine.isFloating(windowID: m.id) {
                return m.id
            }
            return nil
        }
    }

    // MARK: - Overview Synchronization & Frame Inspection

    /// Returns all currently tracked manageable windows across all displays and workspaces,
    /// with `info.bounds` updated to reflect each window's current solved desktop frame.
    public func getAllManagedWindows() -> [ManagedWindow] {
        lock.lock()
        defer { lock.unlock() }

        var solvedPerWorkspace: [UInt64: [WindowID: CGRect]] = [:]
        for (did, area) in displayTilingAreas {
            let ws = activeWorkspaces[did] ?? 0
            if solvedPerWorkspace[ws] == nil {
                switch activeLayoutType {
                case .dwindle:
                    solvedPerWorkspace[ws] = engine.solve(workspaceID: ws, tilingArea: area)
                case .ribbon:
                    solvedPerWorkspace[ws] = niriEngine.solve(workspaceID: ws, displayID: did)
                }
            }
        }

        var results: [ManagedWindow] = []
        results.reserveCapacity(trackedWindows.count)

        for (_, managed) in trackedWindows {
            var copy = managed
            if managed.decision.isTiled,
               let solved = solvedPerWorkspace[managed.workspaceID]?[managed.id] {
                copy.info = WindowInfo(
                    id: managed.info.id,
                    owningPID: managed.info.owningPID,
                    level: managed.info.level,
                    bounds: solved,
                    title: managed.info.title
                )
            }
            results.append(copy)
        }
        return results
    }

    /// Returns managed windows residing on a specific physical or virtual display.
    public func getManagedWindows(forDisplay displayID: CGDirectDisplayID) -> [ManagedWindow] {
        getAllManagedWindows().filter { $0.displayID == displayID }
    }

    /// Returns managed windows residing on a specific workspace.
    public func getManagedWindows(forWorkspace workspaceID: UInt64) -> [ManagedWindow] {
        getAllManagedWindows().filter { $0.workspaceID == workspaceID }
    }

    /// Resolves the current live resting screen frame in Quartz coordinates for a specific window.
    public func currentRestingFrame(for windowID: WindowID) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        guard let managed = trackedWindows[windowID] else { return nil }
        if managed.decision.isTiled {
            let area = displayTilingAreas[managed.displayID] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)
            let solved: [WindowID: CGRect] = {
                switch activeLayoutType {
                case .dwindle:
                    return engine.solve(workspaceID: managed.workspaceID, tilingArea: area)
                case .ribbon:
                    return niriEngine.solve(workspaceID: managed.workspaceID, displayID: managed.displayID)
                }
            }()
            return solved[windowID] ?? managed.info.bounds
        } else {
            return managed.info.bounds
        }
    }

    /// Synchronizes currently managed windows on the given display into an OverviewLayoutEngine instance under lock.
    public func syncToOverview(engine: OverviewLayoutEngine, displayID: CGDirectDisplayID = 0) {
        lock.lock()
        defer { lock.unlock() }

        let targetDisplay = (displayID != 0) ? displayID : (displayTilingAreas.keys.first ?? CGMainDisplayID())
        let displayArea = displayTilingAreas[targetDisplay] ?? CGDisplayBounds(targetDisplay)

        var solvedPerWorkspace: [UInt64: [WindowID: CGRect]] = [:]
        for (did, area) in displayTilingAreas {
            let ws = activeWorkspaces[did] ?? 0
            if solvedPerWorkspace[ws] == nil {
                switch activeLayoutType {
                case .dwindle:
                    solvedPerWorkspace[ws] = self.engine.solve(workspaceID: ws, tilingArea: area)
                case .ribbon:
                    solvedPerWorkspace[ws] = self.niriEngine.solve(workspaceID: ws, displayID: did)
                }
            }
        }

        var manageableWindows: [ManagedWindow] = []
        for (_, managed) in trackedWindows {
            guard managed.decision.isManageable else { continue }
            if displayID != 0 && managed.displayID != targetDisplay { continue }

            var updated = managed
            if managed.decision.isTiled,
               let solved = solvedPerWorkspace[managed.workspaceID]?[managed.id] {
                updated.info = WindowInfo(
                    id: managed.info.id,
                    owningPID: managed.info.owningPID,
                    level: managed.info.level,
                    bounds: solved,
                    title: managed.info.title
                )
            }
            manageableWindows.append(updated)
        }

        engine.populate(windows: manageableWindows, in: displayArea)
    }

    /// Compatibility alias for syncToOverview.
    public func populateOverview(_ overviewEngine: OverviewLayoutEngine, displayID: CGDirectDisplayID = 0) {
        syncToOverview(engine: overviewEngine, displayID: displayID)
    }

    // MARK: - Process Fronting & Window Key Focus (Private SkyLight / CPS SPI)

    /// Activates an application process and elevates target window to key focus
    /// via private SkyLight/CPS SPIs under Universal Ownership.
    /// Completely eliminates NSRunningApplication.activate() and AXUIElement focus/raise calls.
    private func activateProcessAndWindow(pid: pid_t, wid: WindowID, prevWID: WindowID = 0, spaceID: UInt64 = 0) {
        guard pid > 0 else { return }

        var psn = ProcessSerialNumber()
        guard OmniBridge_GetProcessSerialNumber(pid, &psn) else { return }

        // 1. kOmniCPSUserGenerated (0x200) marks user-initiated switch, bypassing focus stealing suppression
        let err = OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)
        if err != .success {
            // Fallback to bring all process windows forward if single-wid fronting rejected
            _ = OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSAllWindows)
        }

        // 2. Chaining _SLPSSetFrontProcessWithOptions with OmniBridge_FocusTargetWindowInProcess
        // to perform window-specific focus handoff and synthetic key elevation without sibling raise
        _ = OmniBridge_FocusTargetWindowInProcess(&psn, wid, prevWID)

        // 3. Bind front process to the target space to prevent cross-space focus bleeding
        if spaceID > 0 && connection.connectionID > 0 {
            _ = OmniBridge_SetSpaceFrontPSN(connection.connectionID, spaceID, psn)
        }
    }

    /// Activates and fronts target window and its owning application process via private SPIs.
    /// Zero public AX mutations, zero AppKit activation calls.
    public func activateAndFocus(wid: WindowID, spaceID: UInt64 = 0) {
        let prevWID: WindowID = {
            lock.lock()
            defer { lock.unlock() }
            return focusedWindowID ?? 0
        }()

        lock.lock()
        guard let managed = trackedWindows[wid] else {
            lock.unlock()
            return
        }
        let pid = managed.info.owningPID
        let targetSpace = (spaceID > 0) ? spaceID : managed.workspaceID
        let did = managed.displayID
        let isCrossSpace = (targetSpace > 0 && targetSpace != (activeWorkspaces[did] ?? 0))
        if isCrossSpace {
            activeWorkspaces[did] = targetSpace
            engine.setActiveWorkspace(targetSpace, for: did)
            niriEngine.setActiveWorkspace(targetSpace, for: did)
        }
        lock.unlock()

        // 1. Atomically order window front in WindowServer
        if connection.connectionID > 0 {
            _ = try? connection.withTransaction(synchronous: true) { txn in
                txn.order(wid: wid, mode: .above, relativeTo: 0)
                txn.setSystemLevel(wid: wid, level: 0)
            }
        }

        // 2. Private CPS/SLS Process Fronting & Window Key Focus
        activateProcessAndWindow(pid: pid, wid: wid, prevWID: prevWID, spaceID: targetSpace)

        // 3. Update focus & restore other windows
        handleWindowFocused(wid: wid, workspaceID: targetSpace)
        _ = applyLayoutToDisplay(displayID: did, workspaceID: targetSpace, animated: true)
    }

    /// Executes the full activation pipeline for a selected window:
    /// atomically orders window front via WindowServer transaction, activates its owning process,
    /// routes workspace switch if cross-space, updates focus, and restores other windows.
    public func activateSelectedWindow(wid: CGWindowID, warpCursor: Bool? = nil) {
        activateAndFocus(wid: wid)
        let shouldWarp = warpCursor ?? warpCursorOnFocus
        if shouldWarp {
            warpCursorTo(windowID: wid)
        }
    }

    // MARK: - Pointer Warp & Server-Side Focus-Follows-Mouse (Feature 42 / R8)

    /// Warps the system cursor to an absolute display coordinate via SLSWarpCursorPosition (MIG 30224).
    /// Updates `lastWarpTimestamp` to enforce anti-ping-pong protection.
    @discardableResult
    public func warpCursorTo(point: CGPoint) -> Bool {
        lock.lock()
        lastWarpTimestamp = Date().timeIntervalSinceReferenceDate
        let cid = connection.connectionID
        lock.unlock()

        guard cid > 0 else { return false }
        let err = OmniBridge_WarpCursorPosition(cid, Float(point.x), Float(point.y))
        return err == .success
    }

    /// Warps the system cursor to the geometric center of the target window.
    @discardableResult
    public func warpCursorTo(windowID: WindowID) -> Bool {
        lock.lock()
        var targetFrame: CGRect?
        if let managed = trackedWindows[windowID] {
            targetFrame = managed.physicalBounds ?? managed.info.bounds
        }
        let cid = connection.connectionID
        lock.unlock()

        if targetFrame == nil && cid > 0 {
            var bounds = CGRect.zero
            if OmniBridge_GetWindowBounds(cid, windowID, &bounds) == .success {
                targetFrame = bounds
            }
        }

        guard let frame = targetFrame, !frame.isEmpty, !frame.isNull else {
            return false
        }

        let center = CGPoint(x: frame.midX, y: frame.midY)
        return warpCursorTo(point: center)
    }

    /// Server-side mouse focus tracking integration via SLSSetMouseFocusWindow (MIG 30088).
    /// Includes a 50ms anti-ping-pong timestamp check to prevent circular focus bounce when FFM is active.
    @discardableResult
    public func setMouseFocusWindow(windowID: WindowID) -> Bool {
        lock.lock()
        let now = Date().timeIntervalSinceReferenceDate
        if now - lastWarpTimestamp < antiPingPongThreshold {
            lock.unlock()
            return false // Suppressed by 50ms anti-ping-pong guard
        }
        let cid = connection.connectionID
        let ffm = focusFollowsMouse
        lock.unlock()

        guard cid > 0 else { return false }
        let err = OmniBridge_SetMouseFocusWindow(cid, windowID)
        if err == .success && ffm && windowID != 0 {
            handleWindowFocused(wid: windowID)
        }
        return err == .success
    }

    /// Convenience alias for setMouseFocusWindow.
    @discardableResult
    public func handleMouseFocus(windowID: WindowID) -> Bool {
        setMouseFocusWindow(windowID: windowID)
    }

    /// Enables or disables server-side mouse focus tracking via SLSTakeMouseFocusTracking (MIG 30698).
    @discardableResult
    public func setMouseFocusTracking(enabled: Bool) -> Bool {
        lock.lock()
        mouseFocusTrackingEnabled = enabled
        let cid = connection.connectionID
        lock.unlock()

        guard cid > 0 else { return false }
        let err = OmniBridge_TakeMouseFocusTracking(cid, enabled)
        return err == .success
    }

    // MARK: - Niri Ribbon Dynamic Operations (Feature 9 & 11)

    /// Consumes an adjacent window into the active column in ribbon layout mode.
    @discardableResult
    public func consumeWindow(direction: Direction, animated: Bool = true) -> Bool {
        guard !preserveNativeWindowSizeInRibbon else { return false }
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard let focused = focusedWindowID, let managed = trackedWindows[focused] else { return nil }
            let ws = managed.workspaceID
            let did = managed.displayID
            if niriEngine.consumeWindow(direction: direction, workspaceID: ws) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Expels the active window into a newly created adjacent column in ribbon layout mode.
    @discardableResult
    public func expelWindow(direction: Direction, animated: Bool = true) -> Bool {
        guard !preserveNativeWindowSizeInRibbon else { return false }
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard let focused = focusedWindowID, let managed = trackedWindows[focused] else { return nil }
            let ws = managed.workspaceID
            let did = managed.displayID
            if niriEngine.expelWindow(direction: direction, workspaceID: ws) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Toggles the active column between normal vertical tiling and tabbed mode.
    @discardableResult
    public func toggleTabMode(animated: Bool = true) -> Bool {
        guard !preserveNativeWindowSizeInRibbon else { return false }
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard let focused = focusedWindowID, let managed = trackedWindows[focused] else { return nil }
            let ws = managed.workspaceID
            let did = managed.displayID
            if niriEngine.toggleTabMode(workspaceID: ws) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Cycles the active column width through presets (1/3, 1/2, 2/3, 1/1).
    @discardableResult
    public func cyclePresetWidth(forward: Bool = true, animated: Bool = true) -> Bool {
        guard !preserveNativeWindowSizeInRibbon else { return false }
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard let focused = focusedWindowID, let managed = trackedWindows[focused] else { return nil }
            let ws = managed.workspaceID
            let did = managed.displayID
            if niriEngine.cyclePresetWidth(forward: forward, workspaceID: ws) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Focuses the adjacent column in the given horizontal direction.
    @discardableResult
    public func focusColumn(direction: Direction, animated: Bool = true) -> WindowID? {
        let result: WindowID? = {
            lock.lock()
            defer { lock.unlock() }

            let ws: UInt64
            let did: CGDirectDisplayID
            if let focused = focusedWindowID, let managed = trackedWindows[focused] {
                ws = managed.workspaceID
                did = managed.displayID
            } else {
                did = currentTargetDisplayID()
                ws = activeWorkspace(for: did)
            }

            let rib = niriEngine.ribbon(for: ws)
            guard !rib.columns.isEmpty else { return nil }

            let curIdx = rib.activeColumnIndex
            let targetIdx: Int
            switch direction {
            case .left: targetIdx = max(0, curIdx - 1)
            case .right: targetIdx = min(rib.columns.count - 1, curIdx + 1)
            default: return nil
            }

            niriEngine.focusColumn(index: targetIdx, in: ws)
            return rib.activeWindowID
        }()

        if let wid = result {
            activateSelectedWindow(wid: wid)
            return wid
        }
        return nil
    }

    /// Moves the active column horizontally in the specified direction.
    @discardableResult
    public func moveColumn(direction: Direction, animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }

            let ws: UInt64
            let did: CGDirectDisplayID
            if let focused = focusedWindowID, let managed = trackedWindows[focused] {
                ws = managed.workspaceID
                did = managed.displayID
            } else {
                did = currentTargetDisplayID()
                ws = activeWorkspace(for: did)
            }

            if niriEngine.moveColumn(direction: direction, workspaceID: ws) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Sets the width of the active column in ribbon mode.
    @discardableResult
    public func setColumnWidth(_ width: ColumnWidth, animated: Bool = true) -> Bool {
        guard !preserveNativeWindowSizeInRibbon else { return false }
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }

            let ws: UInt64
            let did: CGDirectDisplayID
            if let focused = focusedWindowID, let managed = trackedWindows[focused] {
                ws = managed.workspaceID
                did = managed.displayID
            } else {
                did = currentTargetDisplayID()
                ws = activeWorkspace(for: did)
            }

            if niriEngine.setColumnWidth(width, workspaceID: ws) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Adjusts or sets the split ratio for the focused or specified window in Dwindle layout mode.
    @discardableResult
    public func adjustSplitRatio(
        windowID: WindowID? = nil,
        delta: CGFloat? = nil,
        ratio: CGFloat? = nil,
        animated: Bool = true
    ) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard let wid = windowID ?? focusedWindowID, let managed = trackedWindows[wid] else { return nil }
            let ws = managed.workspaceID
            let did = managed.displayID
            let tree = engine.tree(for: ws)
            let success: Bool
            if let r = ratio {
                success = tree.setSplitRatio(windowID: wid, ratio: r)
            } else if let d = delta {
                success = tree.adjustSplitRatio(windowID: wid, delta: d)
            } else {
                success = false
            }
            return success ? (did, ws) : nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    // MARK: - Tier 2: Hyprland Dwindle Operations

    /// Swaps the first and second children of the container enclosing windowID and inverts the split ratio.
    @discardableResult
    public func handleSwapSplit(windowID: WindowID? = nil, animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard activeLayoutType == .dwindle else { return nil }
            guard let wid = windowID ?? focusedWindowID, let managed = trackedWindows[wid] else { return nil }
            let ws = managed.workspaceID
            let did = managed.displayID
            let tree = engine.tree(for: ws)
            return tree.swapSplit(windowID: wid) ? (did, ws) : nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Rotates the parent container's split orientation (horizontal <-> vertical).
    @discardableResult
    public func handleRotateSplit(windowID: WindowID? = nil, clockwise: Bool = true, animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard activeLayoutType == .dwindle else { return nil }
            guard let wid = windowID ?? focusedWindowID, let managed = trackedWindows[wid] else { return nil }
            let ws = managed.workspaceID
            let did = managed.displayID
            let tree = engine.tree(for: ws)
            return tree.rotateSplit(windowID: wid, clockwise: clockwise) ? (did, ws) : nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Moves the window leaf to a primary branch at the root of the tree.
    @discardableResult
    public func handleMoveToRoot(windowID: WindowID? = nil, animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard activeLayoutType == .dwindle else { return nil }
            guard let wid = windowID ?? focusedWindowID, let managed = trackedWindows[wid] else { return nil }
            let ws = managed.workspaceID
            let did = managed.displayID
            let tree = engine.tree(for: ws)
            return tree.moveToRoot(windowID: wid) ? (did, ws) : nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Preselects the split direction for the next window insertion on the target or focused window.
    @discardableResult
    public func handlePreselect(direction: Direction, windowID: WindowID? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let wid = windowID ?? focusedWindowID
        let ws: UInt64
        if let targetWID = wid, let managed = trackedWindows[targetWID] {
            ws = managed.workspaceID
        } else {
            let did = currentTargetDisplayID()
            ws = activeWorkspace(for: did)
        }
        engine.preselect(direction: direction, windowID: wid, workspaceID: ws)
        return true
    }

    /// Clears any active preselected split direction.
    public func clearPreselection(windowID: WindowID? = nil) {
        lock.lock()
        defer { lock.unlock() }
        let ws: UInt64
        if let targetWID = windowID ?? focusedWindowID, let managed = trackedWindows[targetWID] {
            ws = managed.workspaceID
        } else {
            let did = currentTargetDisplayID()
            ws = activeWorkspace(for: did)
        }
        engine.clearPreselection(windowID: windowID, workspaceID: ws)
    }

    // MARK: - Tier 3: Niri Layout Operations

    /// Swaps a window with the active tile in an adjacent column (.left/.right) in-place without moving or restructuring columns.
    @discardableResult
    public func handleSwapWindowInPlace(direction: Direction, windowID: WindowID? = nil, animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard activeLayoutType == .ribbon else { return nil }
            guard let wid = windowID ?? focusedWindowID, let managed = trackedWindows[wid] else { return nil }
            let ws = managed.workspaceID
            let did = managed.displayID
            if niriEngine.swapWindowInPlace(windowID: wid, direction: direction, in: ws) {
                self.focusedWindowID = wid
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Toggles the active column width between its saved width and full viewport width (.proportion(1.0)).
    @discardableResult
    public func maximizeColumn(animated: Bool = true) -> Bool {
        guard !preserveNativeWindowSizeInRibbon else { return false }
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard activeLayoutType == .ribbon else { return nil }
            let ws: UInt64
            let did: CGDirectDisplayID
            if let focused = focusedWindowID, let managed = trackedWindows[focused] {
                ws = managed.workspaceID
                did = managed.displayID
            } else {
                did = currentTargetDisplayID()
                ws = activeWorkspace(for: did)
            }
            if niriEngine.maximizeColumn(workspaceID: ws) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Measures visible neighbor columns sharing the viewport, calculates remaining available width, and expands active column to fill it.
    @discardableResult
    public func expandColumnToAvailableWidth(animated: Bool = true) -> Bool {
        guard !preserveNativeWindowSizeInRibbon else { return false }
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard activeLayoutType == .ribbon else { return nil }
            let ws: UInt64
            let did: CGDirectDisplayID
            if let focused = focusedWindowID, let managed = trackedWindows[focused] {
                ws = managed.workspaceID
                did = managed.displayID
            } else {
                did = currentTargetDisplayID()
                ws = activeWorkspace(for: did)
            }
            if niriEngine.expandColumnToAvailableWidth(workspaceID: ws, displayID: did) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Re-centers the camera projection to the active column.
    @discardableResult
    public func centerColumn(animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard activeLayoutType == .ribbon else { return nil }
            let ws: UInt64
            let did: CGDirectDisplayID
            if let focused = focusedWindowID, let managed = trackedWindows[focused] {
                ws = managed.workspaceID
                did = managed.displayID
            } else {
                did = currentTargetDisplayID()
                ws = activeWorkspace(for: did)
            }
            if niriEngine.centerColumn(workspaceID: ws, displayID: did) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Centers the visible bounding cluster of columns within the viewport.
    @discardableResult
    public func centerVisibleColumns(animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard activeLayoutType == .ribbon else { return nil }
            let ws: UInt64
            let did: CGDirectDisplayID
            if let focused = focusedWindowID, let managed = trackedWindows[focused] {
                ws = managed.workspaceID
                did = managed.displayID
            } else {
                did = currentTargetDisplayID()
                ws = activeWorkspace(for: did)
            }
            if niriEngine.centerVisibleColumns(workspaceID: ws, displayID: did) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Dynamically adjusts fixedHeight on NiriWindowNode by delta and re-solves.
    @discardableResult
    public func setWindowHeight(windowID: WindowID? = nil, delta: CGFloat, animated: Bool = true) -> Bool {
        guard !preserveNativeWindowSizeInRibbon else { return false }
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard activeLayoutType == .ribbon else { return nil }
            guard let wid = windowID ?? focusedWindowID, let managed = trackedWindows[wid] else { return nil }
            let ws = managed.workspaceID
            let did = managed.displayID
            if niriEngine.setWindowHeight(windowID: wid, delta: delta, in: ws, displayID: did) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Resets fixedHeight on NiriWindowNode to nil and re-solves.
    @discardableResult
    public func resetWindowHeight(windowID: WindowID? = nil, animated: Bool = true) -> Bool {
        guard !preserveNativeWindowSizeInRibbon else { return false }
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            guard activeLayoutType == .ribbon else { return nil }
            guard let wid = windowID ?? focusedWindowID, let managed = trackedWindows[wid] else { return nil }
            let ws = managed.workspaceID
            let did = managed.displayID
            if niriEngine.resetWindowHeight(windowID: wid, in: ws) {
                return (did, ws)
            }
            return nil
        }()

        if let (did, ws) = target {
            applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
            return true
        }
        return false
    }

    /// Moves a window to a target workspace (regular numeric ID or special scratchpad name).
    @discardableResult
    public func moveToWorkspace(
        windowID: WindowID? = nil,
        workspace: String,
        silent: Bool = false,
        animated: Bool = true
    ) -> Bool {
        let wid: WindowID? = {
            lock.lock()
            defer { lock.unlock() }
            return windowID ?? focusedWindowID
        }()
        guard let targetWID = wid else { return false }

        let wsTrimmed = workspace.trimmingCharacters(in: .whitespaces)
        if wsTrimmed.hasPrefix("special:") || wsTrimmed == "special" {
            let specialName = SpecialWorkspaceManager.normalizeName(wsTrimmed)
            moveToSpecialWorkspace(windowID: targetWID, toSpecial: specialName, silent: silent)
            return true
        }

        guard let targetWS = UInt64(wsTrimmed) else {
            return false
        }

        let (sourceWS, did, winInfo): (UInt64, CGDirectDisplayID, WindowInfo?) = {
            lock.lock()
            defer { lock.unlock() }
            guard var managed = trackedWindows[targetWID] else { return (0, 0, nil) }
            let source = managed.workspaceID
            let d = managed.displayID
            managed.workspaceID = targetWS
            trackedWindows[targetWID] = managed
            return (source, d, managed.info)
        }()

        guard let info = winInfo else { return false }

        lock.lock()
        engine.remove(windowID: targetWID, workspaceID: sourceWS)
        niriEngine.removeWindow(windowID: targetWID, from: sourceWS)
        engine.insert(window: info, target: nil, workspaceID: targetWS)

        let app = runningApplication(processIdentifier: info.owningPID)
        let ruleEffects = ruleV2Engine.evaluate(
            appID: trackedWindows[targetWID]?.bundleID,
            appName: app?.localizedName ?? trackedWindows[targetWID]?.ownerName ?? "",
            title: info.title,
            initialTitle: info.title,
            isFloating: trackedWindows[targetWID]?.decision.isFloating ?? false,
            isFullscreen: false,
            workspace: "\(targetWS)",
            tag: nil
        )
        let fixedHeight = ruleEffects.size.flatMap { $0.height > 0 ? $0.height : nil }
        let colWidth: ColumnWidth?
        if let cw = ruleEffects.columnWidth {
            colWidth = cw
        } else if let width = ruleEffects.size?.width, width > 0 {
            colWidth = .fixed(width)
        } else {
            colWidth = nil
        }
        let ribbonSize = ribbonSizing(for: info, preferredWidth: colWidth, preferredHeight: fixedHeight)
        niriEngine.addWindow(windowID: targetWID, to: targetWS, startNewColumn: preserveNativeWindowSizeInRibbon, columnWidth: ribbonSize.width, fixedHeight: ribbonSize.height)
        if let cw = ribbonSize.width {
            if let ribbon = niriEngine.ribbons[targetWS] {
                if let colIdx = ribbon.columns.firstIndex(where: { $0.windows.contains(where: { $0.id == targetWID }) }) {
                    ribbon.columns[colIdx].width = cw
                }
            }
        }
        lock.unlock()

        if targetWS > 0 && targetWS != sourceWS && connection.isActive {
            _ = try? connection.withTransaction(synchronous: false) { txn in
                txn.moveWindow(wid: targetWID, toSpace: targetWS)
            }
        }

        applyLayoutToDisplay(displayID: did, workspaceID: sourceWS, animated: animated)
        if targetWS != sourceWS {
            applyLayoutToDisplay(displayID: did, workspaceID: targetWS, animated: animated)
        }
        return true
    }

    /// Updates the default desktop entrance/exit animation style.
    public func setDefaultAnimationStyle(_ style: AnimationStyle) {
        lock.lock()
        defer { lock.unlock() }
        defaultAnimationStyle = style
    }

    /// Migrates a window across displays and workspaces atomically.
    @discardableResult
    public func migrateWindowToDisplay(
        windowID: WindowID,
        fromDisplay: CGDirectDisplayID,
        toDisplay: CGDirectDisplayID,
        animated: Bool = true
    ) -> Bool {
        let (sourceSpace, targetSpace): (UInt64, UInt64) = {
            lock.lock()
            defer { lock.unlock() }
            let source = activeWorkspaces[fromDisplay] ?? 0
            let target = activeWorkspaces[toDisplay] ?? 0
            if var managed = trackedWindows[windowID] {
                managed.displayID = toDisplay
                managed.workspaceID = target
                trackedWindows[windowID] = managed
            }
            return (source, target)
        }()

        niriEngine.moveWindowToDisplay(
            windowID: windowID,
            fromDisplay: fromDisplay,
            toDisplay: toDisplay,
            targetWorkspace: targetSpace
        )

        lock.lock()
        let info = trackedWindows[windowID]?.info
        lock.unlock()

        if let winInfo = info {
            engine.remove(windowID: windowID, workspaceID: sourceSpace)
            engine.insert(window: winInfo, target: nil, workspaceID: targetSpace)
        }

        if targetSpace > 0 && targetSpace != sourceSpace && connection.isActive {
            _ = try? connection.withTransaction(synchronous: false) { txn in
                txn.moveWindow(wid: windowID, toSpace: targetSpace)
            }
        }

        applyLayoutToAllDisplays(animated: animated)
        return true
    }

    // MARK: - Special Workspace Operations

    /// Toggles visibility of a named special workspace on the specified display.
    public func toggleSpecialWorkspace(name: String, on displayID: CGDirectDisplayID? = nil) {
        lock.lock()
        let did = displayID ?? currentTargetDisplayID()
        let transition = specialWorkspaceManager.toggleSpecialWorkspace(
            name: name,
            on: did,
            currentlyFocused: focusedWindowID
        )
        let area = displayTilingAreas[did] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)
        lock.unlock()

        switch transition.action {
        case .open(_, let windowIDs, _):
            // Cancel any in-flight animations and purge pending settle handlers for reopening scratchpad windows
            if let physics = physicsEngine {
                for wid in windowIDs {
                    physics.cancelAnimation(wid: wid)
                }
            }

#if canImport(AppKit)
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    showBackdrop(displayID: did, bounds: area)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.showBackdrop(displayID: did, bounds: area)
                }
            }
#endif
            if connection.isActive {
                _ = try? connection.withTransaction(synchronous: false) { txn in
                    for wid in windowIDs {
                        txn.setSystemLevel(wid: wid, level: SpecialWorkspaceManager.floatingWindowLevel)
                        txn.order(wid: wid, mode: .above, relativeTo: 0)
                        txn.setAlpha(wid: wid, alpha: 1.0)
                    }
                }
            }
            if let physics = physicsEngine, effectiveAnimationsEnabled {
                for wid in windowIDs {
                    let targetRect = physicalBounds(for: wid) ?? currentVisualRect(for: wid) ?? CGRect(x: 100, y: 100, width: 800, height: 600)
                    let geom = WindowAnimationGeometry.makeEntrance(
                        goalRect: targetRect,
                        displayBounds: area,
                        style: defaultAnimationStyle
                    )
                    physics.animateWindow(
                        wid: wid,
                        from: geom.initialRect,
                        to: geom.targetRect,
                        fromAlpha: geom.initialAlpha,
                        toAlpha: geom.targetAlpha
                    )
                }
            }
            if let focusWID = transition.windowToFocus {
                handleWindowFocused(wid: focusWID)
            }

        case .close(_, let windowIDs, _):
#if canImport(AppKit)
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    closeBackdrop(displayID: did)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.closeBackdrop(displayID: did)
                }
            }
#endif
            if let physics = physicsEngine, effectiveAnimationsEnabled, connection.isActive {
                for wid in windowIDs {
                    let curRect = currentVisualRect(for: wid) ?? CGRect(x: 100, y: 100, width: 600, height: 400)
                    let geom = WindowAnimationGeometry.makeExit(
                        currentRect: curRect,
                        displayBounds: area,
                        currentAlpha: 1.0,
                        style: defaultAnimationStyle
                    )
                    physics.animateWindow(
                        wid: wid,
                        from: geom.initialRect,
                        to: geom.targetRect,
                        fromAlpha: geom.initialAlpha,
                        toAlpha: geom.targetAlpha
                    )
                    physics.onSettle(wid: wid) { [weak self] settledWID in
                        guard let self = self else { return }

                        // Verify that the window is still supposed to be closed before committing mode: .out.
                        // If the special workspace was reopened while the exit animation was in-flight,
                        // or if the window was moved to an active workspace, abort ordering out.
                        if let special = self.specialWorkspaceManager.isWindowInSpecialWorkspace(settledWID) {
                            if self.specialWorkspaceManager.displayHostingSpecial(special) != nil {
                                // Special workspace has been reopened: maintain visibility
                                return
                            }
                        } else {
                            // Window unassigned or moved from special workspace: abort order-out
                            return
                        }

                        if self.connection.isActive {
                            _ = try? self.connection.withTransaction(synchronous: false) { txn in
                                txn.order(wid: settledWID, mode: .out)
                                txn.setAlpha(wid: settledWID, alpha: 0.0)
                            }
                        }
                    }
                }
            } else if connection.isActive {
                _ = try? connection.withTransaction(synchronous: false) { txn in
                    for wid in windowIDs {
                        txn.order(wid: wid, mode: .out)
                        txn.setAlpha(wid: wid, alpha: 0.0)
                    }
                }
            }
            if let restoreFocus = transition.windowToFocus {
                handleWindowFocused(wid: restoreFocus)
            }

        case .migrate(_, let windowIDs, let fromDisplay, let toDisplay):
            let fromBounds = displayTilingAreas[fromDisplay] ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
            let toBounds = displayTilingAreas[toDisplay] ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)

#if canImport(AppKit)
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    migrateBackdrop(from: fromDisplay, to: toDisplay, bounds: toBounds)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.migrateBackdrop(from: fromDisplay, to: toDisplay, bounds: toBounds)
                }
            }
#endif

            lock.lock()
            for wid in windowIDs {
                if var managed = trackedWindows[wid] {
                    let oldRect = managed.physicalBounds ?? managed.info.bounds
                    let newRect = SpecialWorkspaceManager.migrateRect(rect: oldRect, from: fromBounds, to: toBounds)
                    managed.physicalBounds = newRect
                    managed.displayID = toDisplay
                    trackedWindows[wid] = managed
                }
            }
            publishGeometrySnapshot()
            lock.unlock()

            if connection.isActive {
                _ = try? connection.withTransaction(synchronous: false) { txn in
                    for wid in windowIDs {
                        txn.setSystemLevel(wid: wid, level: SpecialWorkspaceManager.floatingWindowLevel)
                        txn.order(wid: wid, mode: .above, relativeTo: 0)
                        txn.setAlpha(wid: wid, alpha: 1.0)
                        if let rect = physicalBounds(for: wid) {
                            txn.setRestingFrame(wid: wid, frame: rect, physicalSize: physicalSize(for: wid) ?? rect.size, semantics: .relativeToFrame)
                        }
                    }
                }
            }
            if let focusWID = transition.windowToFocus {
                handleWindowFocused(wid: focusWID)
            }

        case .noOp:
            break
        }
    }

    /// Switches active workspace on the given display (or primary display if not specified) and updates layout.
    public func switchToWorkspace(_ workspaceID: Int, on displayID: CGDirectDisplayID? = nil, animated: Bool = false) {
        lock.lock()
        let did = displayID ?? displayTilingAreas.keys.first ?? 0
        let wsID = UInt64(max(1, workspaceID))
        activeWorkspaces[did] = wsID
        engine.setActiveWorkspace(wsID, for: did)
        niriEngine.setActiveWorkspace(wsID, for: did)
        publishGeometrySnapshot()
        lock.unlock()
        notifyPushEvent(.workspaceChanged(displayID: did, workspaceID: wsID))
        _ = try? syncWithSystem(animated: animated)
    }

    /// Moves a window to a named special workspace.
    public func moveToSpecialWorkspace(
        windowID: WindowID,
        toSpecial name: String,
        silent: Bool = false
    ) {
        lock.lock()
        let normName = SpecialWorkspaceManager.normalizeName(name)

        let managed = trackedWindows[windowID]
        let ws = managed?.workspaceID ?? 0
        let did = managed?.displayID ?? currentTargetDisplayID()

        let isDestinationActive = specialWorkspaceManager.moveToSpecialWorkspace(
            windowID: windowID,
            toSpecial: normName,
            on: did,
            silent: silent
        )

        // Remove from current tiling tree
        engine.remove(windowID: windowID, workspaceID: ws)
        niriEngine.removeWindow(windowID: windowID, from: ws)
        if !isDestinationActive || silent {
            windowAlphas[windowID] = 0.0
        } else {
            windowAlphas[windowID] = 1.0
        }
        lock.unlock()

        if connection.isActive {
            _ = try? connection.withTransaction(synchronous: false) { txn in
                txn.setSystemLevel(wid: windowID, level: SpecialWorkspaceManager.floatingWindowLevel)
                if !isDestinationActive || silent {
                    txn.order(wid: windowID, mode: .out)
                    txn.setAlpha(wid: windowID, alpha: 0.0)
                } else {
                    txn.order(wid: windowID, mode: .above, relativeTo: 0)
                    txn.setAlpha(wid: windowID, alpha: 1.0)
                }
            }
        }

        applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: true)
    }

    /// Syncs configuration (Niri settings, rules v2, and filter matrix) into LiveWindowManager.
    public func applyConfig(_ config: OmniConfig) {
        lock.lock()
        defer { lock.unlock() }

        // Sync rules v2
        ruleV2Engine.setRules(config.rules.rulesV2)
        for s in config.rules.windowRuleV2Strings {
            ruleV2Engine.parseAndAddRule(string: s)
        }

        // Sync Niri settings
        var niriSettings = config.niri.toNiriSettings()
        if preserveNativeWindowSizeInRibbon { niriSettings.windowInset = 0 }
        niriEngine.settings = niriSettings

        // Sync filter matrix
        filterMatrix.floatingBundleIDs = config.rules.allFloatingBundleIDs
        filterMatrix.blacklistedOwnerNames = config.rules.allIgnoredNames.union(WindowFilterMatrix.defaultBlacklistedOwnerNames)
    }

    private func currentTargetDisplayID() -> CGDirectDisplayID {
        lock.lock()
        defer { lock.unlock() }
        if let focused = focusedWindowID, let managed = trackedWindows[focused] {
            return managed.displayID
        }
        return displayTilingAreas.keys.sorted().first ?? (preserveNativeWindowSizeInRibbon ? 0 : CGMainDisplayID())
    }
}

// MARK: - Compatibility Alias
public typealias WindowManagerCoordinator = LiveWindowManager
