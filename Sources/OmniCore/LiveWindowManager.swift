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
        "NotificationCenter", "Spotlight", "Wallpaper", "TextInputMenuAgent",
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

    public init(
        info: WindowInfo,
        bundleID: String? = nil,
        ownerName: String = "",
        displayID: CGDirectDisplayID = 0,
        workspaceID: UInt64 = 0,
        decision: WindowFilterDecision = .tile,
        isFocused: Bool = false,
        physicalSize: CGSize? = nil
    ) {
        self.info = info
        self.bundleID = bundleID
        self.ownerName = ownerName
        self.displayID = displayID
        self.workspaceID = workspaceID
        self.decision = decision
        self.isFocused = isFocused
        self.physicalSize = physicalSize ?? info.bounds.size
    }
}

// MARK: - LiveWindowManager

/// Coordinates live window enumeration, 6-layer filtering, workspace-to-display routing,
/// and synchronization with DwindleLayoutEngine, HyprlandPhysicsEngine, and WindowServer transactions.
public final class LiveWindowManager: @unchecked Sendable {
    private let lock = NSRecursiveLock()

    // Subsystems
    public let engine: DwindleLayoutEngine
    public let physicsEngine: HyprlandPhysicsEngine?
    public let spaceManager: SpaceManager
    public let connection: WindowServerConnection
    public var filterMatrix: WindowFilterMatrix

    // Tracked State
    private var trackedWindows: [WindowID: ManagedWindow] = [:]
    private var displayTilingAreas: [CGDirectDisplayID: CGRect] = [:]
    private var activeWorkspaces: [CGDirectDisplayID: UInt64] = [:]
    private var axDecisionCache: [WindowID: WindowFilterDecision] = [:]
    public private(set) var focusedWindowID: WindowID?

    // Configuration
    public var hasStatusBar: Bool
    public var statusBarHeight: CGFloat
    public var menuBarHeight: CGFloat

    // Callbacks
    public var onLayoutUpdated: (@Sendable ([WindowID: CGRect]) -> Void)?
    public var onFocusChanged: (@Sendable (WindowID, String?, String?) -> Void)?

    // Lifecycle
    public private(set) var isListening: Bool = false

    public init(
        engine: DwindleLayoutEngine = DwindleLayoutEngine(settings: .default),
        physicsEngine: HyprlandPhysicsEngine? = nil,
        spaceManager: SpaceManager = SpaceManager(),
        connection: WindowServerConnection = WindowServerConnection.current,
        filterMatrix: WindowFilterMatrix = WindowFilterMatrix(),
        hasStatusBar: Bool = false,
        statusBarHeight: CGFloat = 32.0,
        menuBarHeight: CGFloat = 25.0
    ) {
        self.engine = engine
        self.physicsEngine = physicsEngine
        self.spaceManager = spaceManager
        self.connection = connection
        self.filterMatrix = filterMatrix
        self.hasStatusBar = hasStatusBar
        self.statusBarHeight = statusBarHeight
        self.menuBarHeight = menuBarHeight
    }

    // MARK: - Screen Geometry & Workspace Mapping (Quartz Coordinates)

    /// Calculates usable screen rectangle in Quartz coordinates (top-left origin).
    public static func calculateUsableTilingArea(
        displayBounds: CGRect,
        hasStatusBar: Bool = false,
        statusBarHeight: CGFloat = 32.0,
        menuBarHeight: CGFloat = 25.0
    ) -> CGRect {
        let topMargin: CGFloat = hasStatusBar ? statusBarHeight : menuBarHeight
        return CGRect(
            x: displayBounds.origin.x,
            y: displayBounds.origin.y + topMargin,
            width: displayBounds.width,
            height: max(100.0, displayBounds.height - topMargin)
        )
    }

    /// Recalculates usable tiling areas in Quartz coordinates for all active displays.
    public func refreshDisplayGeometries() {
        lock.lock()
        defer { lock.unlock() }

        var displayIDs = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        if CGGetActiveDisplayList(16, &displayIDs, &count) == .success && count > 0 {
            for i in 0..<Int(count) {
                let did = displayIDs[i]
                let bounds = CGDisplayBounds(did)
                let usable = Self.calculateUsableTilingArea(
                    displayBounds: bounds,
                    hasStatusBar: hasStatusBar,
                    statusBarHeight: statusBarHeight,
                    menuBarHeight: menuBarHeight
                )
                displayTilingAreas[did] = usable
                engine.setDisplayArea(usable, for: did)
            }
        } else {
            // Fallback for non-GUI / test environments
            let defaultBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
            let usable = Self.calculateUsableTilingArea(
                displayBounds: defaultBounds,
                hasStatusBar: hasStatusBar,
                statusBarHeight: statusBarHeight,
                menuBarHeight: menuBarHeight
            )
            displayTilingAreas[0] = usable
            engine.setDisplayArea(usable, for: 0)
        }

        // Synchronize active workspace per display from SpaceManager if available
        if let displays = try? spaceManager.getDisplaySpaces() {
            for d in displays {
                let spaceID = d.activeSpaceID > 0 ? d.activeSpaceID : 1
                activeWorkspaces[d.id] = spaceID
                engine.setActiveWorkspace(spaceID, for: d.id)
            }
        } else {
            // Default 1:1 workspace mapping
            for did in displayTilingAreas.keys {
                if activeWorkspaces[did] == nil {
                    activeWorkspaces[did] = UInt64(did)
                    engine.setActiveWorkspace(activeWorkspaces[did]!, for: did)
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
        return displayTilingAreas.keys.sorted().first ?? CGMainDisplayID()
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
    }

    /// Sets explicit active workspace.
    public func setActiveWorkspace(_ workspaceID: UInt64, for displayID: CGDirectDisplayID) {
        lock.lock()
        defer { lock.unlock() }
        activeWorkspaces[displayID] = workspaceID
        engine.setActiveWorkspace(workspaceID, for: displayID)
    }

    // MARK: - Live Window Discovery & 6-Layer Filtering

    /// Discovers windows and evaluates them against the strict 6-layer filter matrix.
    /// If `rawList` is passed, evaluates that payload (useful for synthetic unit tests).
    public func discoverWindows(from rawList: [[String: Any]]? = nil) -> [ManagedWindow] {
        let list: [[String: Any]]
        if let passed = rawList {
            list = passed
        } else {
            let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
            guard let unmanagedList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
                return []
            }
            list = unmanagedList
        }

        var results: [ManagedWindow] = []
        results.reserveCapacity(list.count)

        for dict in list {
            guard let meta = RawWindowMetadata.from(dictionary: dict) else { continue }

            // Extract bundle ID if process is running
            let app = NSRunningApplication(processIdentifier: meta.pid)
            let bundleID = app?.bundleIdentifier ?? (dict["kCFBundleIdentifier"] as? String)

            // Check cached AX decision or evaluate
            var decision: WindowFilterDecision
            lock.lock()
            let cached = axDecisionCache[meta.wid]
            lock.unlock()

            if let c = cached {
                decision = c
            } else {
                // Layer 1 to 5
                decision = filterMatrix.evaluate(metadata: meta, bundleID: bundleID)

                // Layer 6: If passes Layers 1-5 as tile, inspect AXSubrole
                if decision == .tile && app != nil {
                    decision = inspectAccessibilitySubrole(wid: meta.wid, pid: meta.pid, fallback: decision)
                    lock.lock()
                    axDecisionCache[meta.wid] = decision
                    lock.unlock()
                }
            }

            guard decision.isManageable else { continue }

            let center = CGPoint(x: meta.bounds.midX, y: meta.bounds.midY)
            let did = displayID(for: center)
            let ws = activeWorkspace(for: did)

            let windowInfo = WindowInfo(
                id: meta.wid,
                owningPID: meta.pid,
                level: meta.layer,
                bounds: meta.bounds,
                title: meta.title
            )

            let managed = ManagedWindow(
                info: windowInfo,
                bundleID: bundleID,
                ownerName: meta.ownerName,
                displayID: did,
                workspaceID: ws,
                decision: decision,
                isFocused: false
            )
            results.append(managed)
        }

        return results
    }

    private func inspectAccessibilitySubrole(
        wid: WindowID,
        pid: pid_t,
        fallback: WindowFilterDecision
    ) -> WindowFilterDecision {
        guard let unmanagedAX = OmniBridge_CopyWindowAXElement(pid, wid) else {
            return fallback
        }
        let axElem = unmanagedAX.takeRetainedValue()

        // Short timeout (50ms) to avoid hanging on unresponsive apps
        AXUIElementSetMessagingTimeout(axElem, 0.05)

        var subroleRef: CFTypeRef?
        var roleRef: CFTypeRef?

        _ = AXUIElementCopyAttributeValue(axElem, kAXSubroleAttribute as CFString, &subroleRef)
        _ = AXUIElementCopyAttributeValue(axElem, kAXRoleAttribute as CFString, &roleRef)

        let subrole = subroleRef as? String
        let role = roleRef as? String

        if let subrole = subrole {
            if subrole == (kAXDialogSubrole as String) || subrole == (kAXSystemDialogSubrole as String) {
                return .float(reason: .axDialogOrSheet)
            }
            if subrole == (kAXFloatingWindowSubrole as String) {
                return .float(reason: .axFloatingWindow)
            }
        }
        if let role = role, role == (kAXSheetRole as String) {
            return .float(reason: .axDialogOrSheet)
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
                engine.insert(window: w.info, target: nil, workspaceID: w.workspaceID)
            } else {
                engine.setFloating(windowID: w.id, isFloating: true)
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
            axDecisionCache.removeValue(forKey: wid)
        }

        // 2. Insert or update live windows
        for window in liveWindows {
            if window.decision.isTiled {
                engine.insert(window: window.info, target: nil, workspaceID: window.workspaceID)
            } else {
                engine.setFloating(windowID: window.id, isFloating: true)
            }
        }

        // 3. Solve and apply layout
        return applyLayoutToAllDisplays(animated: animated)
    }

    // MARK: - Discrete Lifecycle Event Handling

    public func handleWindowCreated(
        window: WindowInfo,
        target: WindowID? = nil,
        workspaceID: UInt64? = nil,
        animated: Bool = true
    ) {
        lock.lock()
        defer { lock.unlock() }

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

        let app = NSRunningApplication(processIdentifier: window.owningPID)
        let bundleID = app?.bundleIdentifier
        var decision = filterMatrix.evaluate(metadata: raw, bundleID: bundleID)
        if decision == .tile && app != nil {
            decision = inspectAccessibilitySubrole(wid: window.id, pid: window.owningPID, fallback: decision)
        }

        guard decision.isManageable else { return }

        let managed = ManagedWindow(
            info: window,
            bundleID: bundleID,
            ownerName: app?.localizedName ?? "",
            displayID: did,
            workspaceID: ws,
            decision: decision,
            isFocused: true
        )

        trackedWindows[window.id] = managed
        axDecisionCache[window.id] = decision

        if decision.isTiled {
            engine.insert(window: window, target: target, workspaceID: ws)
        } else {
            engine.setFloating(windowID: window.id, isFloating: true)
        }

        applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)

        let tree = engine.tree(for: managed.workspaceID)
        if let leaf = tree.root?.findNode(for: window.id), leaf.isTabbed, leaf.windowID != window.id {
            // Inactive tab update — do not steal focus or fire onFocusChanged
        } else {
            focusedWindowID = window.id
            onFocusChanged?(window.id, managed.ownerName, window.title)
        }
    }

    public func handleWindowDestroyed(
        wid: WindowID,
        workspaceID: UInt64? = nil,
        animated: Bool = true
    ) {
        lock.lock()
        defer { lock.unlock() }

        let managed = trackedWindows.removeValue(forKey: wid)
        axDecisionCache.removeValue(forKey: wid)
        if focusedWindowID == wid {
            focusedWindowID = nil
        }

        let ws = workspaceID ?? managed?.workspaceID ?? 0
        let did = managed?.displayID ?? 0

        engine.remove(windowID: wid, workspaceID: ws)
        applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
    }

    public func handleWindowFocused(
        wid: WindowID,
        workspaceID: UInt64? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }

        guard let window = trackedWindows[wid] else {
            return
        }
        focusedWindowID = wid

        let ws = workspaceID ?? window.workspaceID
        engine.tree(for: ws).focusedWindowID = wid

        onFocusChanged?(wid, window.ownerName, window.info.title)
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
    }

    @discardableResult
    public func handleDirectionalMove(direction: Direction) -> WindowID? {
        let targetID: WindowID? = {
            lock.lock()
            defer { lock.unlock() }

            guard let focused = focusedWindowID else { return nil }
            let ws = trackedWindows[focused]?.workspaceID ?? 0

            if let next = engine.moveInDirection(windowID: focused, direction: direction, workspaceID: ws) {
                return next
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

            let tree = engine.tree(for: ws)
            if tree.swapInDirection(windowID: focused, direction: direction) {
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
    public func handleSwap(targetID: WindowID, animated: Bool = true) -> Bool {
        let target: (CGDirectDisplayID, UInt64)? = {
            lock.lock()
            defer { lock.unlock() }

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

            let tree = engine.tree(for: ws)
            if tree.moveWindowInDirection(windowID: focused, direction: direction) {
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
            if pid > 0, let app = NSRunningApplication(processIdentifier: pid) {
                app.activate()
            }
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

    // MARK: - Physical Window Repositioning (Accessibility IPC)

    /// Physically positions and resizes an on-screen application window via Accessibility IPC
    /// with boundaries clamp avoidance and timeout protection.
    /// If minimum size constraints prevent the window from fitting target bounds,
    /// atomically applies a hardware scale affine transform via WindowServer transaction.
    public func applyPhysicalFrame(wid: WindowID, pid: pid_t? = nil, targetBounds: CGRect) {
        let owningPID: pid_t
        if let p = pid {
            owningPID = p
        } else {
            lock.lock()
            owningPID = trackedWindows[wid]?.info.owningPID ?? 0
            lock.unlock()
        }
        guard owningPID > 0, owningPID != getpid() else { return }
        guard let unmanagedAX = OmniBridge_CopyWindowAXElement(owningPID, wid) else { return }
        let axElem = unmanagedAX.takeRetainedValue()
        AXUIElementSetMessagingTimeout(axElem, 0.05)
        _ = OmniBridge_SetWindowPosition(axElem, targetBounds.origin)
        _ = OmniBridge_SetWindowSize(axElem, targetBounds.size)
        _ = OmniBridge_SetWindowPosition(axElem, targetBounds.origin)

        // Query physical bounds via restricted WindowServer SPI to detect minimum size enforcement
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

        lock.lock()
        if var managed = trackedWindows[wid] {
            managed.physicalSize = physSize
            trackedWindows[wid] = managed
        }
        lock.unlock()
        engine.setPhysicalSize(windowID: wid, size: physSize)

        // Apply hardware scale transform atomically via WindowServer transaction if window exceeds tile
        if connection.isActive {
            _ = try? connection.withTransaction(synchronous: false) { [physSize] txn in
                txn.setTile(wid: wid, targetBounds: targetBounds, physicalSize: physSize)
            }
        }
    }

    // MARK: - Layout Application & VBlank Transaction Batching

    @discardableResult
    private func applyLayoutToDisplay(
        displayID: CGDirectDisplayID,
        workspaceID: UInt64,
        animated: Bool
    ) -> [WindowID: CGRect] {
        let (solved, toPosition, tabGroups): ([WindowID: CGRect], [(WindowID, pid_t, CGRect)], [(activeID: WindowID?, allIDs: [WindowID])]) = {
            lock.lock()
            defer { lock.unlock() }

            let area = displayTilingAreas[displayID] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)

            let solved: [WindowID: CGRect]
            if connection.isActive {
                solved = (try? connection.withTransaction(synchronous: false) { [self] mutTxn in
                    self.engine.applyLayout(
                        workspaceID: workspaceID,
                        displayID: displayID,
                        tilingArea: area,
                        transaction: &mutTxn,
                        physicsEngine: self.physicsEngine,
                        animated: animated
                    )
                }) ?? engine.solve(workspaceID: workspaceID, tilingArea: area)
            } else if let physics = physicsEngine, animated {
                solved = engine.applyLayout(
                    workspaceID: workspaceID,
                    displayID: displayID,
                    tilingArea: area,
                    physicsEngine: physics,
                    animated: true
                )
            } else {
                solved = engine.solve(workspaceID: workspaceID, tilingArea: area)
            }

            var toPos: [(WindowID, pid_t, CGRect)] = []
            for (wid, rect) in solved {
                if let managed = trackedWindows[wid], managed.decision.isTiled {
                    toPos.append((wid, managed.info.owningPID, rect))
                }
            }

            let currentTree = engine.tree(for: workspaceID)
            let leaves = currentTree.root?.collectLeaves() ?? []
            var groups: [(activeID: WindowID?, allIDs: [WindowID])] = []
            for leaf in leaves where leaf.isTabbed {
                groups.append((activeID: leaf.windowID, allIDs: leaf.tabbedWindowIDs))
            }

            onLayoutUpdated?(solved)
            return (solved, toPos, groups)
        }()

        for (wid, pid, rect) in toPosition {
            applyPhysicalFrame(wid: wid, pid: pid, targetBounds: rect)
        }

        // Commit full display layout downscale batch and Z-order guarantee atomically
        if connection.isActive && (!toPosition.isEmpty || !tabGroups.isEmpty) {
            _ = try? connection.withTransaction(synchronous: false) { [self] txn in
                for (wid, _, targetRect) in toPosition {
                    let physSize = self.physicalSize(for: wid) ?? targetRect.size
                    txn.setTile(wid: wid, targetBounds: targetRect, physicalSize: physSize)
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

        return solved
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
            let solved = applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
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
        lock.lock()
        defer { lock.unlock() }
        return trackedWindows[id]?.physicalSize ?? trackedWindows[id]?.info.bounds.size ?? engine.physicalSize(for: id)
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
                solvedPerWorkspace[ws] = engine.solve(workspaceID: ws, tilingArea: area)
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
            let solved = engine.solve(workspaceID: managed.workspaceID, tilingArea: area)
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
                solvedPerWorkspace[ws] = self.engine.solve(workspaceID: ws, tilingArea: area)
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

    /// Executes the full activation pipeline for a selected window:
    /// atomically orders window front via WindowServer transaction, activates its owning process,
    /// routes workspace switch if cross-space, updates focus, and restores other windows.
    public func activateSelectedWindow(wid: CGWindowID) {
        lock.lock()
        guard let managed = trackedWindows[wid] else {
            lock.unlock()
            return
        }
        let pid = managed.info.owningPID
        let spaceID = managed.workspaceID
        let did = managed.displayID
        let isCrossSpace = (spaceID > 0 && spaceID != (activeWorkspaces[did] ?? 0))
        if isCrossSpace {
            activeWorkspaces[did] = spaceID
            engine.setActiveWorkspace(spaceID, for: did)
        }
        lock.unlock()

        // 1. Atomically order window front in WindowServer
        if connection.connectionID > 0 {
            _ = try? connection.withTransaction(synchronous: true) { txn in
                txn.order(wid: wid, mode: .above, relativeTo: 0)
                txn.setSystemLevel(wid: wid, level: 0)
            }
        }

        // 2. Activate application process
        if pid > 0, let app = NSRunningApplication(processIdentifier: pid) {
            app.activate()
        }

        // 3. Accessibility elevation fallback
        if pid > 0, let unmanagedAX = OmniBridge_CopyWindowAXElement(pid, wid) {
            let axElem = unmanagedAX.takeRetainedValue()
            _ = OmniBridge_RaiseWindow(axElem)
            _ = OmniBridge_FocusWindow(axElem)
        }

        // 4. Update focus & restore other windows
        handleWindowFocused(wid: wid, workspaceID: spaceID)
        _ = applyLayoutToDisplay(displayID: did, workspaceID: spaceID, animated: true)
    }
}

// MARK: - Compatibility Alias
public typealias WindowManagerCoordinator = LiveWindowManager
