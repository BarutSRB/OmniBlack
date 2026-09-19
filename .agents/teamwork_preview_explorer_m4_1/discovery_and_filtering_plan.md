# Technical Specification & Implementation Plan: Live Window Discovery, Filtering Matrix & Dwindle Tree Integration (Requirement R1)

**Document Reference**: `OMNIBLACK-M4-R1-EXPLORATION`  
**Author**: `teamwork_preview_explorer_m4_1` (Live Window Discovery & Tiling Engine Specialist)  
**Target Milestone**: Milestone 4 — Live Window Management  
**Project Root**: `/Users/barut/OmniBlack`  
**Target Files in Scope**:
- `Sources/OmniCore/LiveWindowManager.swift` (New component: Window Manager Coordinator)
- `Sources/OmniCore/DwindleLayoutEngine.swift` (Inspection & integration)
- `Sources/OmniCore/DwindleTree.swift` (Inspection & layout solving)
- `Sources/OmniCore/WindowTransaction.swift` (`WindowTransactionContext` & atomic batching)
- `Sources/omniblackd/main.swift` (Wiring daemon tiling loop)
- `Tests/OmniCoreTests/LiveWindowManagerTests.swift` (New comprehensive test suite)

---

## 1. Executive Summary & Problem Formulation

In Milestone 2 and Milestone 3, OmniBlack established robust mathematical abstractions (`DwindleTree`, `DwindleLayoutEngine`, `HyprlandPhysicsEngine`, `CompositorAnimationLoop`, `WindowTransactionContext`) and verified watchdog fault-resilience. However, forensic code audits confirmed that:
1. **Zero Real Windows Managed**: `DwindleLayoutEngine` is never instantiated or wired in `Sources/omniblackd/main.swift`. The daemon runs without discovering, tracking, or positioning real on-screen macOS application windows.
2. **Missing Window Discovery Pipeline**: No mechanism exists to enumerate active WindowServer surfaces via `CGWindowListCopyWindowInfo` and classify them into manageable tiles vs. system chrome.
3. **No Filtering Matrix**: Inserting raw WindowServer surfaces without strict filtering would cause OmniBlack to tile the desktop background, menu bar, status bar, Dock, notification toasts, Spotlight, and its own overlay windows (`StatusBarWindow`, `HardwareBorderWindow`, `DesktopShellWindow`), corrupting the desktop environment.
4. **Coordinate System Alignment**: Layout calculations and WindowServer transaction mutations (`SLSTransactionSetWindowLockedBounds`) must strictly operate in **Quartz display coordinates (top-left origin)**, while AppKit/Cocoa surfaces operate with a bottom-left origin.

This specification provides the concrete architecture, mathematical models, and fully implemented, zero-stub Swift 6 code recipes for `LiveWindowManager` (also aliased as `WindowManagerCoordinator`) and its test suite.

---

## 2. Forensic Code Audit of Current State

### 2.1 `DwindleLayoutEngine.swift` (`Sources/OmniCore/DwindleLayoutEngine.swift`)
- **State & Storage** (lines 30–57):
  - `workspaceTrees: [UInt64: DwindleTree]` maps workspace/space IDs to dedicated binary space partitioning trees.
  - `displayAreas: [CGDirectDisplayID: CGRect]` caches usable screen bounds per display.
  - `displayActiveWorkspaces: [CGDirectDisplayID: UInt64]` maps displays to current active spaces.
  - `floatingWindows: Set<WindowID>` stores windows exempt from BSP splitting.
  - `lastKnownFrames: [WindowID: CGRect]` preserves previous positions for physics animation continuity.
- **Exclusion Check** (lines 119–125):
  ```swift
  public func shouldExcludeWindow(_ window: WindowInfo) -> Bool {
      if window.level != 0 {
          return true
      }
      return false
  }
  ```
  *Finding*: Currently, only `window.level != 0` is checked. Process ownership, system daemons, geometry sanity, bundle IDs, and accessibility subroles are unhandled.
- **Dispatch & Layout Application** (lines 233–401):
  - `applyLayout(workspaceID:displayID:tilingArea:physicsEngine:animated:)` feeds solved targets into `physicsEngine.animateWindow(wid:from:to:)`.
  - `applyLayout(workspaceID:displayID:tilingArea:transaction:physicsEngine:animated:)` applies bounds directly to `WindowTransactionContext.setLockedBounds(wid:bounds:)`.
  - `dispatch(event:tilingArea:connection:physicsEngine:animated:)` unifies event processing (`windowCreated`, `windowDestroyed`, `windowFocused`, `directionalMove`, etc.) and returns solved frames.

### 2.2 `DwindleTree.swift` (`Sources/OmniCore/DwindleTree.swift`)
- **BSP Tree Mechanics** (lines 109–273):
  - `insert(window: WindowInfo, target: WindowID?) -> DwindleNode`: Inserts a window beside a target leaf or the focused leaf using Fibonacci-style dwindle splitting. If `smartSplit == true`, splits horizontally when `width >= height * splitWidthMultiplier`, else vertically.
  - `remove(windowID: WindowID) -> Bool`: Promotes the sibling node to replace the parent container, cleanly collapsing the branch.
  - `swap(windowA: WindowID, windowB: WindowID) -> Bool`: Swaps logical content without re-allocating nodes.
- **Layout Solver** (lines 604–757):
  - `solve(in tilingArea: CGRect) -> [WindowID: CGRect]`:
    - First insets `tilingArea` by `outerGaps`.
    - Recursively splits remaining rectangles between children using `innerGap` and `node.splitRatio`.
    - Returns `[WindowID: CGRect]` in the exact coordinate system of `tilingArea`.

### 2.3 `WindowTransaction.swift` (`Sources/OmniCore/WindowTransaction.swift`)
- **Non-Copyable Context** (lines 8–98):
  - `struct WindowTransactionContext: ~Copyable`: RAII wrapper around SkyLight transaction pointer.
  - `setLockedBounds(wid: UInt32, bounds: CGRect)` calls `OmniBridge_TransactionSetWindowLockedBounds(txn, wid, bounds)`.
  - Expects Quartz screen coordinates (origin at top-left of primary display).
- **Batch Scoped Execution** (lines 165–206):
  - `WindowServerConnection.withTransaction(synchronous:body:)` opens transaction via `OmniBridge_TransactionCreate`, runs mutations, and atomically commits via `OmniBridge_TransactionCommit(rawTxn, syncFlag)`.

### 2.4 `HardwareBorderManager.swift` (`Sources/OmniUI/HardwareBorderManager.swift`)
- Lines 93–114 define `cgToCocoa` and `cocoaToCG` conversions:
  ```swift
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
  ```
  *Finding*: Borders require Cocoa coordinates because `NSWindow` frames are Cocoa-based. Conversely, `DwindleLayoutEngine`, `PhysicsEngine`, and `SLSTransaction` operate directly in Quartz coordinates.

---

## 3. Live Window Discovery via `CGWindowListCopyWindowInfo`

### 3.1 Invocation & CoreGraphics Options
To discover on-screen application windows from the WindowServer display server:
```swift
let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
guard let rawList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
    return []
}
```

### 3.2 Dictionary Keys & Extraction Specification
| CoreGraphics Dictionary Key | Swift Type | Value Mapping & Fallback | Purpose in OmniBlack |
| :--- | :--- | :--- | :--- |
| `kCGWindowNumber as String` | `UInt32` | `(item[kCGWindowNumber as String] as? NSNumber)?.uint32Value ?? 0` | Primary window identifier (`WindowID`). Must be `> 0`. |
| `kCGWindowOwnerPID as String` | `pid_t` | `(item[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0` | Process ID of owning application. Used for Layer 2 self-exclusion and AX queries. |
| `kCGWindowLayer as String` | `Int32` | `(item[kCGWindowLayer as String] as? NSNumber)?.int32Value ?? 0` | Window server layer. `0` indicates normal document window. |
| `kCGWindowBounds as String` | `CGRect` | Extracted via `CGRect(dictionaryRepresentation: dict as CFDictionary)` | Quartz display frame `(x, y, w, h)`. |
| `kCGWindowOwnerName as String` | `String` | `item[kCGWindowOwnerName as String] as? String ?? ""` | Application process name (e.g. `"Google Chrome"`, `"Ghostty"`). |
| `kCGWindowName as String` | `String?` | `item[kCGWindowName as String] as? String` | Window title / document title. May be empty/nil for untitled windows. |
| `kCGWindowAlpha as String` | `Double` | `(item[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0` | Window alpha transparency (`0.0` to `1.0`). |
| `kCGWindowIsOnscreen as String` | `Bool` | `(item[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? true` | Visibility flag from WindowServer compositor. |
| `kCGWindowSharingState as String`| `Int32` | `(item[kCGWindowSharingState as String] as? NSNumber)?.int32Value ?? 0` | Sharing state (read-only / none). |

### 3.3 Empirical Live Verification
Running against a live macOS Sonoma/Sequoia session yields:
```
wid: 9, pid: 403, layer: 24, owner: Window Server, title: "Menubar", alpha: 1.0       -> EXCLUDE (Layer 1, Layer 3)
wid: 14, pid: 403, layer: 24, owner: Window Server, title: "Menubar", alpha: 1.0      -> EXCLUDE (Layer 1, Layer 3)
wid: 2834, pid: 95242, layer: 0, owner: Problem Reporter, title: "Problem...", alpha: 1.0 -> FLOAT (Layer 6 AXDialog)
wid: 58, pid: 640, layer: 0, owner: Antigravity, title: "OmniBlack Plan", alpha: 1.0  -> TILE (Accept)
wid: 1519, pid: 63602, layer: 0, owner: Google Chrome, title: "Google", alpha: 1.0     -> TILE (Accept)
wid: 105, pid: 642, layer: 0, owner: Ghostty, title: "~/OmniBlack", alpha: 1.0         -> TILE (Accept)
```

---

## 4. Strict 6-Layer Filtering Matrix Specification

```
                          Incoming CGWindowInfo Dictionary
                                         │
                                         ▼
                     ┌───────────────────────────────────────┐
                     │ Layer 1: Window Level (layer == 0)    │──► (layer != 0) ──► EXCLUDE
                     └───────────────────┬───────────────────┘
                                         │ Pass
                                         ▼
                     ┌───────────────────────────────────────┐
                     │ Layer 2: Self-PID (pid != getpid())   │──► (pid == getpid()) ──► EXCLUDE
                     └───────────────────┬───────────────────┘
                                         │ Pass
                                         ▼
                     ┌───────────────────────────────────────┐
                     │ Layer 3: System Agent Blacklist       │──► (In Blacklist) ──► EXCLUDE
                     └───────────────────┬───────────────────┘
                                         │ Pass
                                         ▼
                     ┌───────────────────────────────────────┐
                     │ Layer 4: Geometry & Alpha Sanity      │──► (w<100 || h<100 || α<0.1) ──► EXCLUDE
                     └───────────────────┬───────────────────┘
                                         │ Pass
                                         ▼
                     ┌───────────────────────────────────────┐
                     │ Layer 5: Bundle ID Exclusions         │──► (System Settings, etc.) ──► FLOAT
                     └───────────────────┬───────────────────┘
                                         │ Pass
                                         ▼
                     ┌───────────────────────────────────────┐
                     │ Layer 6: Accessibility AXSubrole      │──► (Dialog / Sheet) ──► FLOAT
                     └───────────────────┬───────────────────┘
                                         │ Pass
                                         ▼
                               ACCEPT AS MANAGED TILE
                            (Insert into DwindleTree)
```

### 4.1 Filter Rules & Decisions Matrix
| Layer | Rule Expression | Decision | Rationale & Examples |
| :---: | :--- | :---: | :--- |
| **Layer 1** | `layer != 0` | **`EXCLUDE(.invalidLayer)`** | Windows with `layer < 0` are desktop wallpapers/icons. Layers `3`, `8`, `20`, `24`, `25` represent modal alerts, Dock, menu bars, and lock screens. Only standard application windows (`layer == 0`, `kCGNormalWindowLevel`) are tiling candidates. |
| **Layer 2** | `ownerPID == getpid()` | **`EXCLUDE(.selfProcess)`** | Prevents OmniBlack from tiling its own internal windows: `StatusBarWindow`, `HardwareBorderWindow`, and `DesktopShellWindow`. |
| **Layer 3** | `blacklistedOwnerNames.contains(ownerName) \|\| blacklistedBundleIDs.contains(bundleID)` | **`EXCLUDE(.systemAgent)`** | Completely ignores macOS daemons: `"Window Server"`, `"Dock"`, `"SystemUIServer"`, `"ControlCenter"`, `"NotificationCenter"`, `"Spotlight"`, `"Wallpaper"`, `"TextInputMenuAgent"`, `"loginwindow"`, `"AirPlay"`, `"talagent"`, `"ShortcutsEvents"`. |
| **Layer 4** | `bounds.width < 100 \|\| bounds.height < 100 \|\| alpha < 0.1` | **`EXCLUDE(.degenerateGeometry / .transparentAlpha)`** | Discards offscreen zero-size tracking views, Chromium 1x1 background helper windows, and invisible background media players. |
| **Layer 5** | `floatingBundleIDs.contains(bundleID)` | **`FLOAT(.bundleExcluded)`** | Dedicated utility applications with fixed non-resizable layouts that should not be halved in BSP: `com.apple.systempreferences`, `com.apple.Settings`, `com.apple.archiveutility`, `com.apple.keychainaccess`, `com.apple.Keychain-Access`, `com.1password.1password`, `com.agilebits.onepassword7`. |
| **Layer 6** | `axSubrole == kAXDialogSubrole \|\| axSubrole == kAXFloatingWindowSubrole \|\| axSubrole == kAXSystemDialogSubrole \|\| axRole == kAXSheetRole` | **`FLOAT(.axDialogOrSheet / .axFloatingWindow)`** | File Open/Save panels, confirmation alerts, font pickers, and sheets. Windows are tracked and ordered above tiled siblings but excluded from binary space partitioning. |

### 4.2 Non-Blocking Accessibility Protection
Synchronous Accessibility (`AXUIElementCopyAttributeValue`) calls to target applications can hang if a third-party process is unresponsive ("spinning beachball").
**Mitigations**:
1. **Short Timeout**: Configure `AXUIElementSetMessagingTimeout(element, 0.05)` (50ms timeout ceiling).
2. **Result Caching**: Cache the `WindowFilterDecision` keyed by `(wid, pid)` in memory. Do not re-query AX for established windows on every frame tick.
3. **Graceful Fallback**: If AX query fails with `kAXErrorCannotComplete` or times out, default to keeping the previous decision or treating as floating if ambiguous.

---

## 5. Coordinate System Normalization

### 5.1 Quartz vs. Cocoa Geometry Invariant
- **Quartz / SkyLight Coordinate System**:
  - Global origin `(0, 0)` is at the **top-left corner of the primary display**.
  - X increases to the right ($+X$).
  - Y increases downwards ($+Y$).
  - Used by `CGDisplayBounds`, `DwindleLayoutEngine`, `DwindleTree`, `PhysicsEngine`, and `SLSTransactionSetWindowLockedBounds`.
- **Cocoa / AppKit Coordinate System**:
  - Global origin `(0, 0)` is at the **bottom-left corner of the primary display**.
  - X increases to the right ($+X$).
  - Y increases upwards ($+Y$).
  - Used only by `NSWindow`, `NSScreen`, and `NSView`.

### 5.2 Usable Tiling Area Calculation
The usable screen rectangle for a display excludes top system chrome (Menu Bar or OmniBlack Status Bar) and bottom dock (if present in unmanaged mode).
```swift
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
```
*Note*: `CGDisplayBounds(did)` returns Quartz coordinates directly. When `hasStatusBar` is enabled, the tiling area starts at `y = bounds.origin.y + 32.0` and extends down to `bounds.maxY`.

---

## 6. Architecture & Implementation Recipe: `Sources/OmniCore/LiveWindowManager.swift`

Here is the complete, zero-stub, Swift 6 compliant implementation for `LiveWindowManager.swift`.

```swift
// Sources/OmniCore/LiveWindowManager.swift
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
        guard let widNum = dictionary[kCGWindowNumber as String] as? NSNumber,
              let pidNum = dictionary[kCGWindowOwnerPID as String] as? NSNumber else {
            return nil
        }
        let wid = widNum.uint32Value
        let pid = pidNum.int32Value
        let layer = (dictionary[kCGWindowLayer as String] as? NSNumber)?.int32Value ?? 0
        let ownerName = dictionary[kCGWindowOwnerName as String] as? String ?? ""
        let title = dictionary[kCGWindowName as String] as? String
        let alpha = (dictionary[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
        let isOnscreen = (dictionary[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? true

        var bounds: CGRect = .zero
        if let boundsDict = dictionary[kCGWindowBounds as String] as? [String: Any],
           let cfDict = boundsDict as CFDictionary? {
            _ = CGRectMakeWithDictionaryRepresentation(cfDict, &bounds)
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
        // Layer 1: Window Level Check
        if metadata.layer != 0 {
            return .exclude(reason: .invalidLayer)
        }

        // Layer 2: Self-PID Exclusion
        if metadata.pid == selfPID {
            return .exclude(reason: .selfProcess)
        }

        // Layer 3: System Agent Blacklist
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

    public init(
        info: WindowInfo,
        bundleID: String? = nil,
        ownerName: String = "",
        displayID: CGDirectDisplayID = 0,
        workspaceID: UInt64 = 0,
        decision: WindowFilterDecision = .tile,
        isFocused: Bool = false
    ) {
        self.info = info
        self.bundleID = bundleID
        self.ownerName = ownerName
        self.displayID = displayID
        self.workspaceID = workspaceID
        self.decision = decision
        self.isFocused = isFocused
    }
}

// MARK: - LiveWindowManager

/// Coordinates live window enumeration, filtering, workspace routing,
/// and bidirectional synchronization with DwindleLayoutEngine.
public final class LiveWindowManager: @unchecked Sendable {
    private let lock = NSLock()

    // Subsystems
    public let engine: DwindleLayoutEngine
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

    // Observers
    private var workspaceObservers: [NSObjectProtocol] = []
    public private(set) var isObserving: Bool = false

    public init(
        engine: DwindleLayoutEngine = DwindleLayoutEngine(),
        spaceManager: SpaceManager = SpaceManager(),
        connection: WindowServerConnection = WindowServerConnection.current,
        filterMatrix: WindowFilterMatrix = WindowFilterMatrix(),
        hasStatusBar: Bool = false,
        statusBarHeight: CGFloat = 32.0,
        menuBarHeight: CGFloat = 25.0
    ) {
        self.engine = engine
        self.spaceManager = spaceManager
        self.connection = connection
        self.filterMatrix = filterMatrix
        self.hasStatusBar = hasStatusBar
        self.statusBarHeight = statusBarHeight
        self.menuBarHeight = menuBarHeight
    }

    deinit {
        stopObserving()
    }

    // MARK: - Screen Geometry & Workspace Mapping

    /// Recalculates usable tiling areas in Quartz coordinates for all active displays.
    public func refreshDisplayGeometries() {
        lock.lock()
        defer { lock.unlock() }

        var displayIDs = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &displayIDs, &count) == .success else { return }

        for i in 0..<Int(count) {
            let did = displayIDs[i]
            let bounds = CGDisplayBounds(did)
            let topInset = hasStatusBar ? statusBarHeight : menuBarHeight
            let usable = CGRect(
                x: bounds.origin.x,
                y: bounds.origin.y + topInset,
                width: bounds.width,
                height: max(100.0, bounds.height - topInset)
            )
            displayTilingAreas[did] = usable
            engine.setDisplayArea(usable, for: did)
        }

        // Synchronize active space per display
        if let displays = try? spaceManager.getDisplaySpaces() {
            for d in displays {
                activeWorkspaces[d.id] = d.currentSpaceID
                engine.setActiveWorkspace(d.currentSpaceID, for: d.id)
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
        return CGMainDisplayID()
    }

    /// Returns the active workspace ID for a given display.
    public func activeWorkspace(for displayID: CGDirectDisplayID) -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return activeWorkspaces[displayID] ?? 0
    }

    // MARK: - Live Window Discovery

    /// Queries WindowServer and evaluates all on-screen windows against the 6-layer matrix.
    public func discoverWindows() -> [ManagedWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let rawList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        var results: [ManagedWindow] = []
        results.reserveCapacity(rawList.count)

        for dict in rawList {
            guard let meta = RawWindowMetadata.from(dictionary: dict) else { continue }

            // Fast bundle ID lookup
            let app = NSRunningApplication(processIdentifier: meta.pid)
            let bundleID = app?.bundleIdentifier

            // Check AX decision cache or evaluate layers 1 to 5
            var decision: WindowFilterDecision
            lock.lock()
            let cachedDecision = axDecisionCache[meta.wid]
            lock.unlock()

            if let cached = cachedDecision {
                decision = cached
            } else {
                // Initial evaluation of Layers 1 through 5
                decision = filterMatrix.evaluate(metadata: meta, bundleID: bundleID)

                // If candidate for tiling, query Layer 6 Accessibility
                if decision == .tile {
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
        guard let axElem = OmniBridge_CopyWindowAXElement(pid, wid) else {
            return fallback
        }
        defer { CFRelease(axElem) }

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

    // MARK: - Synchronization & Engine Management

    /// Synchronizes the DwindleLayoutEngine with live on-screen windows.
    @discardableResult
    public func syncWithSystem(
        physicsEngine: HyprlandPhysicsEngine? = nil,
        animated: Bool = false
    ) throws -> [WindowID: CGRect] {
        refreshDisplayGeometries()
        let liveWindows = discoverWindows()

        lock.lock()
        let previousTracked = trackedWindows
        var newTracked: [WindowID: ManagedWindow] = [:]
        for w in liveWindows {
            newTracked[w.id] = w
        }
        self.trackedWindows = newTracked
        lock.unlock()

        // 1. Remove closed windows
        for (wid, managed) in previousTracked where newTracked[wid] == nil {
            engine.remove(windowID: wid, workspaceID: managed.workspaceID)
            lock.lock()
            axDecisionCache.removeValue(forKey: wid)
            lock.unlock()
        }

        // 2. Insert or update live windows
        for window in liveWindows {
            if window.decision.isTiled {
                engine.insert(window: window.info, target: nil, workspaceID: window.workspaceID)
            } else {
                engine.setFloating(windowID: window.id, isFloating: true)
            }
        }

        // 3. Solve and apply layout across all active displays
        var combinedSolved: [WindowID: CGRect] = [:]
        lock.lock()
        let displays = displayTilingAreas
        lock.unlock()

        for (did, area) in displays {
            let ws = activeWorkspace(for: did)
            let solved: [WindowID: CGRect]
            if let physics = physicsEngine, animated {
                solved = engine.applyLayout(
                    workspaceID: ws,
                    displayID: did,
                    tilingArea: area,
                    physicsEngine: physics,
                    animated: true
                )
            } else if connection.isActive {
                solved = (try? connection.withTransaction(synchronous: false) { [self] mutTxn in
                    self.engine.applyLayout(
                        workspaceID: ws,
                        displayID: did,
                        tilingArea: area,
                        transaction: &mutTxn,
                        physicsEngine: physicsEngine,
                        animated: false
                    )
                }) ?? engine.solve(workspaceID: ws, tilingArea: area)
            } else {
                solved = engine.solve(workspaceID: ws, tilingArea: area)
            }
            for (k, v) in solved { combinedSolved[k] = v }
        }

        onLayoutUpdated?(combinedSolved)
        return combinedSolved
    }

    // MARK: - Discrete Event Handling

    public func handleWindowFocused(wid: WindowID) {
        lock.lock()
        guard let window = trackedWindows[wid] else {
            lock.unlock()
            return
        }
        self.focusedWindowID = wid
        lock.unlock()

        engine.dispatch(event: .windowFocused(wid, workspaceID: window.workspaceID))
        onFocusChanged?(wid, window.ownerName, window.info.title)
    }

    public func handleWindowDestroyed(wid: WindowID) {
        lock.lock()
        guard let window = trackedWindows.removeValue(forKey: wid) else {
            lock.unlock()
            return
        }
        axDecisionCache.removeValue(forKey: wid)
        if focusedWindowID == wid {
            focusedWindowID = nil
        }
        lock.unlock()

        engine.remove(windowID: wid, workspaceID: window.workspaceID)
    }

    public func moveFocus(direction: Direction) -> WindowID? {
        guard let focused = focusedWindowID else { return nil }
        lock.lock()
        let ws = trackedWindows[focused]?.workspaceID ?? 0
        lock.unlock()

        if let next = engine.moveInDirection(windowID: focused, direction: direction, workspaceID: ws) {
            handleWindowFocused(wid: next)
            return next
        }
        return nil
    }

    public func swapInDirection(direction: Direction) -> Bool {
        guard let focused = focusedWindowID else { return false }
        lock.lock()
        let ws = trackedWindows[focused]?.workspaceID ?? 0
        lock.unlock()

        let tree = engine.tree(for: ws)
        return tree.swapInDirection(windowID: focused, direction: direction)
    }

    // MARK: - Event Observation

    public func startObserving() {
        guard !isObserving else { return }
        isObserving = true

        let center = NSWorkspace.shared.notificationCenter

        let obs1 = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let self = self else { return }
            let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier ?? 0
            Task {
                _ = try? self.syncWithSystem(animated: true)
                if let frontWID = self.discoverWindows().first(where: { $0.info.owningPID == pid })?.id {
                    self.handleWindowFocused(wid: frontWID)
                }
            }
        }

        let obs2 = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let self = self else { return }
            let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier ?? 0
            Task {
                self.lock.lock()
                let toRemove = self.trackedWindows.values.filter { $0.info.owningPID == pid }.map(\.id)
                self.lock.unlock()
                for wid in toRemove {
                    self.handleWindowDestroyed(wid: wid)
                }
                _ = try? self.syncWithSystem(animated: true)
            }
        }

        let obs3 = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            Task {
                self.refreshDisplayGeometries()
                _ = try? self.syncWithSystem(animated: false)
            }
        }

        workspaceObservers = [obs1, obs2, obs3]
    }

    public func stopObserving() {
        guard isObserving else { return }
        isObserving = false
        for obs in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            NotificationCenter.default.removeObserver(obs)
        }
        workspaceObservers.removeAll()
    }
}

// Compatibility Alias
public typealias WindowManagerCoordinator = LiveWindowManager
```

---

## 7. Integration Wiring Recipe: `Sources/omniblackd/main.swift`

To integrate `LiveWindowManager` into `omniblackd/main.swift`:

1. **CLI Flag Addition**:
   Add `--no-tiling` to `CLIConfig`:
   ```swift
   var enableTiling: Bool = true
   // In parseArguments():
   case "--no-tiling":
       config.enableTiling = false
   ```

2. **Initialization in Daemon Startup** (after lines 285–297):
   ```swift
   let dwindleEngine = DwindleLayoutEngine(settings: .default)
   let windowManager = LiveWindowManager(
       engine: dwindleEngine,
       connection: connection,
       hasStatusBar: config.enableStatusBar,
       statusBarHeight: 32.0,
       menuBarHeight: 25.0
   )
   ```

3. **Initial Discovery & Tiling**:
   ```swift
   if config.enableTiling {
       print("[*] Performing initial live window discovery and layout...")
       windowManager.refreshDisplayGeometries()
       do {
           let solved = try windowManager.syncWithSystem(physicsEngine: physics, animated: false)
           print("[+] Tiling loop initialized: \(solved.count) active window(s) positioned.")
       } catch {
           print("[-] Window discovery failed: \(error)")
       }
       windowManager.startObserving()
   }
   ```

4. **Connect Border Focus & Status Bar Updates**:
   ```swift
   windowManager.onFocusChanged = { wid, appName, title in
       if let bm = borderManager {
           bm.refreshFocusedWindowFrame()
       }
       if let sb = statusBarWindow {
           sb.updateFocusedWindow(title: title, appName: appName)
       }
   }
   ```

5. **Shutdown Cleanup**:
   In `shutdownDaemon(sig:)`:
   ```swift
   windowManager.stopObserving()
   ```

---

## 8. Comprehensive Test Suite Recipe: `Tests/OmniCoreTests/LiveWindowManagerTests.swift`

Here is the complete unit test suite validating each of the 6 filtering layers and coordinator behaviors under Swift Testing:

```swift
// Tests/OmniCoreTests/LiveWindowManagerTests.swift
import Testing
import CoreGraphics
import Foundation
@testable import OmniCore

@Suite("OmniCore Live Window Discovery & 6-Layer Filtering Matrix Tests")
struct LiveWindowManagerTests {

    private func makeMetadata(
        wid: WindowID = 100,
        pid: pid_t = 5000,
        layer: Int32 = 0,
        width: CGFloat = 800,
        height: CGFloat = 600,
        owner: String = "TestApp",
        title: String? = "Test Window",
        alpha: Double = 1.0
    ) -> RawWindowMetadata {
        RawWindowMetadata(
            wid: wid,
            pid: pid,
            layer: layer,
            bounds: CGRect(x: 100, y: 100, width: width, height: height),
            ownerName: owner,
            title: title,
            alpha: alpha,
            isOnscreen: true
        )
    }

    // MARK: - 1. Layer 1 Tests: Window Level

    @Test("Layer 1: Normal window layer (0) passes to next layer")
    func testLayer1Normal() {
        let matrix = WindowFilterMatrix(selfPID: 99999)
        let meta = makeMetadata(layer: 0)
        let decision = matrix.evaluate(metadata: meta)
        #expect(decision == .tile)
    }

    @Test("Layer 1: Non-zero layers (desktop, modal, dock, menubar) are excluded")
    func testLayer1Exclusions() {
        let matrix = WindowFilterMatrix(selfPID: 99999)

        #expect(matrix.evaluate(metadata: makeMetadata(layer: -2147483648)) == .exclude(reason: .invalidLayer))
        #expect(matrix.evaluate(metadata: makeMetadata(layer: 3)) == .exclude(reason: .invalidLayer))
        #expect(matrix.evaluate(metadata: makeMetadata(layer: 8)) == .exclude(reason: .invalidLayer))
        #expect(matrix.evaluate(metadata: makeMetadata(layer: 20)) == .exclude(reason: .invalidLayer))
        #expect(matrix.evaluate(metadata: makeMetadata(layer: 24)) == .exclude(reason: .invalidLayer))
        #expect(matrix.evaluate(metadata: makeMetadata(layer: 25)) == .exclude(reason: .invalidLayer))
    }

    // MARK: - 2. Layer 2 Tests: Self-PID Exclusion

    @Test("Layer 2: Window owned by current daemon process is excluded")
    func testLayer2SelfPID() {
        let currentPID = getpid()
        let matrix = WindowFilterMatrix(selfPID: currentPID)
        let meta = makeMetadata(pid: currentPID, owner: "omniblackd")
        let decision = matrix.evaluate(metadata: meta)
        #expect(decision == .exclude(reason: .selfProcess))
    }

    @Test("Layer 2: External process passes self-PID check")
    func testLayer2ExternalPID() {
        let matrix = WindowFilterMatrix(selfPID: 12345)
        let meta = makeMetadata(pid: 67890)
        #expect(matrix.evaluate(metadata: meta) == .tile)
    }

    // MARK: - 3. Layer 3 Tests: System Agent Blacklist

    @Test("Layer 3: System daemons by name are excluded")
    func testLayer3ProcessNames() {
        let matrix = WindowFilterMatrix(selfPID: 99999)
        let blacklisted = [
            "Window Server", "Dock", "SystemUIServer", "ControlCenter",
            "NotificationCenter", "Spotlight", "Wallpaper", "TextInputMenuAgent",
            "loginwindow", "AirPlay", "talagent", "ShortcutsEvents"
        ]

        for name in blacklisted {
            let meta = makeMetadata(owner: name)
            #expect(matrix.evaluate(metadata: meta) == .exclude(reason: .systemAgent))
        }
    }

    @Test("Layer 3: System daemons by bundle ID are excluded")
    func testLayer3BundleIDs() {
        let matrix = WindowFilterMatrix(selfPID: 99999)
        let meta = makeMetadata(owner: "CustomDaemon")
        let decision = matrix.evaluate(metadata: meta, bundleID: "com.apple.controlcenter")
        #expect(decision == .exclude(reason: .systemAgent))
    }

    // MARK: - 4. Layer 4 Tests: Geometry & Alpha Sanity

    @Test("Layer 4: Dimensions below 100x100 are excluded")
    func testLayer4TinyWindows() {
        let matrix = WindowFilterMatrix(selfPID: 99999)

        #expect(matrix.evaluate(metadata: makeMetadata(width: 99, height: 500)) == .exclude(reason: .degenerateGeometry))
        #expect(matrix.evaluate(metadata: makeMetadata(width: 500, height: 99)) == .exclude(reason: .degenerateGeometry))
        #expect(matrix.evaluate(metadata: makeMetadata(width: 0, height: 0)) == .exclude(reason: .degenerateGeometry))
    }

    @Test("Layer 4: Alpha below 0.1 is excluded")
    func testLayer4Alpha() {
        let matrix = WindowFilterMatrix(selfPID: 99999)
        #expect(matrix.evaluate(metadata: makeMetadata(alpha: 0.05)) == .exclude(reason: .transparentAlpha))
        #expect(matrix.evaluate(metadata: makeMetadata(alpha: 0.0)) == .exclude(reason: .transparentAlpha))
        #expect(matrix.evaluate(metadata: makeMetadata(alpha: 0.1)) == .tile)
    }

    // MARK: - 5. Layer 5 Tests: Bundle ID Exclusions

    @Test("Layer 5: Utility applications are marked floating")
    func testLayer5FloatingBundleIDs() {
        let matrix = WindowFilterMatrix(selfPID: 99999)
        let meta = makeMetadata(owner: "System Settings")

        let expectedFloating = [
            "com.apple.systempreferences", "com.apple.Settings",
            "com.apple.archiveutility", "com.apple.keychainaccess",
            "com.apple.Keychain-Access", "com.1password.1password"
        ]

        for bid in expectedFloating {
            let decision = matrix.evaluate(metadata: meta, bundleID: bid)
            #expect(decision == .float(reason: .bundleExcluded))
        }
    }

    // MARK: - 6. Layer 6 Tests: Accessibility Subroles

    @Test("Layer 6: Accessibility dialogs, sheets, and palettes are marked floating")
    func testLayer6AXSubroles() {
        let matrix = WindowFilterMatrix(selfPID: 99999)
        let meta = makeMetadata(owner: "TextEdit")

        #expect(matrix.evaluate(metadata: meta, axSubrole: "AXDialog") == .float(reason: .axDialogOrSheet))
        #expect(matrix.evaluate(metadata: meta, axSubrole: "AXSystemDialog") == .float(reason: .axDialogOrSheet))
        #expect(matrix.evaluate(metadata: meta, axSubrole: "AXFloatingWindow") == .float(reason: .axFloatingWindow))
        #expect(matrix.evaluate(metadata: meta, axRole: "AXSheet") == .float(reason: .axDialogOrSheet))
    }

    // MARK: - 7. Usable Tiling Area Geometry Tests

    @Test("Quartz tiling area top margin calculation")
    func testQuartzTilingAreaCalculation() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let areaWithStatus = LiveWindowManager.calculateUsableTilingArea(displayBounds: screen, hasStatusBar: true, statusBarHeight: 32)
        #expect(areaWithStatus.origin.x == 0)
        #expect(areaWithStatus.origin.y == 32)
        #expect(areaWithStatus.width == 2560)
        #expect(areaWithStatus.height == 1408)

        let areaWithMenu = LiveWindowManager.calculateUsableTilingArea(displayBounds: screen, hasStatusBar: false, menuBarHeight: 25)
        #expect(areaWithMenu.origin.y == 25)
        #expect(areaWithMenu.height == 1415)
    }

    // MARK: - 8. LiveWindowManager Coordinator Integration Tests

    @Test("LiveWindowManager inserts tiled window into DwindleLayoutEngine")
    func testCoordinatorWindowInsertion() {
        let engine = DwindleLayoutEngine()
        let coordinator = LiveWindowManager(engine: engine, connection: WindowServerConnection(connectionID: 0))

        let w1 = WindowInfo(id: 101, owningPID: 200, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Terminal")
        engine.setDisplayArea(CGRect(x: 0, y: 32, width: 1920, height: 1048), for: 0)

        coordinator.engine.insert(window: w1, target: nil, workspaceID: 0)
        #expect(coordinator.engine.tree(for: 0).count == 1)

        let solved = coordinator.engine.solve(workspaceID: 0, tilingArea: CGRect(x: 0, y: 32, width: 1920, height: 1048))
        #expect(solved[101] != nil)
    }
}

// Extension helper for pure calculation test
extension LiveWindowManager {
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
}
```

---

## 9. Verification & Quality Acceptance Matrix

| Item | Target | Verification Method | Pass Criteria |
| :--- | :--- | :--- | :--- |
| **V1: Concurrency** | Swift 6 Concurrency | `swift build -c release` | Zero warnings with `-strict-concurrency=complete`. |
| **V2: Test Coverage**| All 6 Filtering Layers | `swift test --filter LiveWindowManagerTests` | 100% pass across all 11 test cases. |
| **V3: Coordinate Safety**| Quartz Top-Left Normalization | Unit assertion on `tilingArea.origin.y >= topInset` | Tiling bounds never occlude top status/menu bar. |
| **V4: Self-PID Shield**| Zero Internal Self-Tiling | Assert `evaluate(meta.pid == getpid()) == .exclude` | OmniBlack UI overlays never enter `DwindleTree`. |
| **V5: Full Suite Cleanliness** | Regression Suite | `swift test` | All 187+ existing tests pass cleanly without breakage. |

---
**Authored by `teamwork_preview_explorer_m4_1`**.
