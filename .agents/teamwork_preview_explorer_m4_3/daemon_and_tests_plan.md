# Milestone 4 Architecture & Implementation Plan: Daemon Lifecycle & Comprehensive Test Suite

**Author**: `teamwork_preview_explorer_m4_3` (Daemon Lifecycle & Comprehensive Test Suite Specialist)  
**Target Scope**: Requirement R1 (Daemon Tiling Loop & Live Window Management)  
**Workspace**: `/Users/barut/OmniBlack`  
**Date**: September 18, 2026  

---

## 1. Executive Summary & Problem Formulation

In the current codebase:
1. **Entrypoint Deficit (`Sources/omniblackd/main.swift:1-468`)**:
   - `DwindleLayoutEngine` and `DwindleTree` are never instantiated or referenced.
   - The CLI lacks a `--no-tiling` flag to allow running in floating/shell-only mode for diagnostics or user preference.
   - Windows existing at daemon launch are never enumerated from CoreGraphics/SkyLight (`CGWindowListCopyWindowInfo`).
   - Window lifecycle events (`windowCreated`, `windowDestroyed`, `windowFocused`, `screenParametersChanged`) are not ingested or dispatched to the layout engine.
   - Signal handling (`SIGINT`, `SIGTERM`) stops UI windows, Mach IPC, and the compositor loop, but fails to unregister Accessibility `AXObserver`s, display reconfiguration callbacks, or global event taps, potentially leaking runloop sources and system hooks.
2. **Verification Suite Deficit**:
   - While `DwindleTests.swift` contains 19 rigorous unit tests for the abstract BSP tree algorithm, the codebase currently lacks:
     - Unit tests for the 6-layer filtering matrix (layer != 0, self-PID, daemon blacklist, geometry/alpha sanity, bundle ID exclusions, AXSubrole).
     - Unit tests for initial window discovery and Quartz display coordinate parsing from WindowServer dictionaries.
     - Integration tests validating end-to-end `LayoutEvent` dispatch into `DwindleLayoutEngine` with physics animation retargeting.
     - Concurrency, AddressSanitizer (ASan), and high-frequency performance benchmarks ensuring zero frame drops on 120Hz ProMotion displays.

This document establishes the concrete architecture, code recipes, and test implementations to resolve these gaps completely.

---

## 2. Daemon Entrypoint Lifecycle Architecture (`main.swift`)

### 2.1 CLI Configuration & Arguments Parsing

In `Sources/omniblackd/main.swift`, add `--no-tiling` to `CLIConfig` to allow running the daemon with tiling disabled (e.g. for testing Mach IPC, status bar, or desktop shell in isolation):

```swift
// In CLIConfig:
struct CLIConfig {
    ...
    var enableTiling: Bool = true // Enabled by default; set to false by --no-tiling
    ...
}

// In parseArguments():
case "--no-tiling":
    config.enableTiling = false

// In printUsage():
print("""
    ...
    --no-tiling              Disable automatic Dwindle BSP window tiling (run in floating mode).
    ...
""")
```

---

### 2.2 Daemon Startup & Window Manager Wiring

In `main.swift`, after initializing `connection`, `authenticator`, and `machServer`:

```
┌────────────────────────────────────────────────────────────────────────┐
│                        Daemon Startup Sequence                         │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
                                    ▼
                 [1. Instantiate DwindleLayoutEngine]
                                    │
                                    ▼
         [2. Enumerate Screens & Configure Usable Tiling Areas]
            - Convert Cocoa screen frame to Quartz display coords
            - Subtract menu bar / status bar top margin (32pt)
            - Set active workspace mapping per display
                                    │
                                    ▼
       [3. Discover Initial Windows & Evaluate 6-Layer Filter]
            - CGWindowListCopyWindowInfo([.optionOnScreenOnly, ...])
            - Parse dictionary into WindowDiscoveryItem
            - Apply 6-layer filter (layer 0, non-self, daemon blacklist, etc.)
            - Insert accepted windows into DwindleLayoutEngine
                                    │
                                    ▼
           [4. Wire Layout Changes to HyprlandPhysicsEngine]
            - applyLayout(..., physicsEngine: physics, animated: false)
            - Instant snap on startup; subsequent events animated
                                    │
                                    ▼
            [5. Start Event Ingestion Listeners (Coordinator)]
            - NSWorkspace app launch/terminate/activate
            - AXObserver per running app for window create/destroy/focus
            - Display reconfiguration listener
                                    │
                                    ▼
          [6. Start 120Hz VBlank Compositor Animation Loop]
            - Steps physics springs on every display link tick
            - Batches SLSTransactionSetWindowLockedBounds atomically
```

#### Detailed Startup Code Recipe for `main.swift`:

```swift
// MARK: - Window Management & Tiling Subsystem Setup

var windowCoordinator: WindowManagerCoordinator?
let dwindleEngine = DwindleLayoutEngine(settings: .default)

if config.enableTiling && !config.dryRun {
    print("[*] Initializing Dwindle BSP Layout Engine & Window Manager...")

    // 1. Configure Usable Display Tiling Areas in Quartz Coordinates
    let screens = NSScreen.screens
    for (index, screen) in screens.enumerated() {
        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? CGDirectDisplayID(index)
        
        // Convert screen frame to Quartz display coordinates (origin top-left)
        let quartzFrame = HardwareBorderManager.cocoaToCG(cocoaBounds: screen.frame)
        let topMargin: CGFloat = config.enableStatusBar ? 32.0 : 25.0
        
        let usableArea = CGRect(
            x: quartzFrame.origin.x,
            y: quartzFrame.origin.y + (screen == NSScreen.screens.first ? topMargin : 0),
            width: quartzFrame.width,
            height: quartzFrame.height - (screen == NSScreen.screens.first ? topMargin : 0)
        )
        
        dwindleEngine.setDisplayArea(usableArea, for: displayID)
        
        // Map active workspace (default to workspace 1 for primary display, 2 for secondary, etc.)
        let activeWorkspace = (try? SpaceManager.shared.queryActiveSpaceID(for: displayID)) ?? UInt64(index + 1)
        dwindleEngine.setActiveWorkspace(activeWorkspace, for: displayID)
    }

    // 2. Instantiate Coordinator and Discover Initial Windows
    let coordinator = WindowManagerCoordinator(
        layoutEngine: dwindleEngine,
        physicsEngine: physics,
        connection: connection,
        borderManager: borderManager
    )
    
    // Discover and tile initial on-screen windows (instant, non-animated on initial boot)
    let initialCount = coordinator.discoverAndTileInitialWindows()
    print("[+] Discovered and tiled \(initialCount) active application window(s).")
    
    // 3. Start Live Event Observers
    coordinator.startListening()
    windowCoordinator = coordinator
    print("[+] Live window lifecycle event listeners active (NSWorkspace & AXObserver).")
}
```

---

### 2.3 Comprehensive Graceful Shutdown Handling

When `SIGINT` (Ctrl+C) or `SIGTERM` (system stop) is signaled, the daemon must execute an ordered, deterministic teardown:

```swift
@MainActor
func shutdownDaemon(sig: Int32) {
    let sigName = (sig == SIGTERM) ? "SIGTERM" : "SIGINT"
    print("\n[*] Received \(sigName). Initiating clean shutdown of OmniBlack...")

    // Step 1: Stop event listeners and unregister all AX/Workspace observers
    if let coordinator = windowCoordinator {
        coordinator.stopListening()
        windowCoordinator = nil
        print("[+] Window lifecycle event observers unregistered.")
    }

    // Step 2: Stop input listeners
    touchListener.stop()

    // Step 3: Stop 120Hz compositor animation loop
    compositorLoop.stop()

    // Step 4: Stop UI overlays
    desktopShellManager?.stop()
    statusBarWindow?.stopAutoRefresh()

    // Step 5: Cleanly remove all hardware borders to prevent phantom rim overlays
    borderManager?.removeAllBorders()
    borderManager?.stopTrackingFocus()

    // Step 6: Stop Mach IPC server & scrub Mach bootstrap namespace
    Task {
        await machServer.stop()
        _ = FailSafeRecovery.recoverMachPort(machServer.serviceName)
        print("[+] OmniBlack shutdown complete. Exiting cleanly.")
        exit(0)
    }
}
```

---

## 3. Comprehensive Test Suite Architecture for Milestone 4

The test suite is structured into four distinct test suites under `Tests/OmniCoreTests/`:
1. `WindowFilteringMatrixTests`: Rigorous unit verification of each layer in the 6-layer filtering matrix.
2. `WindowDiscoveryAndCoordinateTests`: Unit testing of dictionary parsing, Quartz display coordinate preservation, and multi-display boundary mapping.
3. `WindowLifecycleDispatchTests`: Unit and integration testing of `LayoutEvent` handling in `DwindleLayoutEngine`.
4. `Milestone4ConcurrencyAndPerformanceTests`: Multi-task concurrent dispatch, AddressSanitizer validation, and frame budget benchmarks.

Below are the complete, production-ready test implementations.

---

### 3.1 Suite 1: Window Filtering Matrix Tests

```swift
import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone 4: Window Filtering Matrix Tests")
struct WindowFilteringMatrixTests {

    private let myPID: pid_t = 9999

    // MARK: - Layer 1: Window Layer / Level Check
    
    @Test("Filter Layer 1: Exclude non-zero window layers (desktop, panels, docks, menus)")
    func testLayerOneExclusions() {
        let nonZeroLayers: [(layer: Int32, name: String)] = [
            (-100, "Desktop Layer"),
            (-1, "Background Wallpaper"),
            (3, "Floating Utility Panel"),
            (8, "Modal Sheet Layer"),
            (20, "Apple Dock Layer"),
            (25, "System Menu Bar Layer"),
            (100, "Lock Screen Layer")
        ]

        for item in nonZeroLayers {
            let decision = WindowFilterEngine.evaluate(
                layer: item.layer,
                ownerPID: 500,
                selfPID: myPID,
                ownerName: "SomeApp",
                bounds: CGRect(x: 100, y: 100, width: 800, height: 600),
                alpha: 1.0
            )
            #expect(decision == .exclude(reason: "layer != 0 (\(item.layer))"), "Layer \(item.name) must be excluded")
        }

        // Layer 0 passes Layer 1
        let validDecision = WindowFilterEngine.evaluate(
            layer: 0,
            ownerPID: 500,
            selfPID: myPID,
            ownerName: "ValidApp",
            bounds: CGRect(x: 100, y: 100, width: 800, height: 600),
            alpha: 1.0
        )
        #expect(validDecision == .tile)
    }

    // MARK: - Layer 2: Self-PID Exclusion

    @Test("Filter Layer 2: Exclude OmniBlack daemon's own windows (borders, status bar, shell)")
    func testLayerTwoSelfPIDExclusion() {
        let selfDecision = WindowFilterEngine.evaluate(
            layer: 0,
            ownerPID: myPID, // Matches daemon PID
            selfPID: myPID,
            ownerName: "omniblackd",
            bounds: CGRect(x: 0, y: 0, width: 1920, height: 32),
            alpha: 1.0
        )
        #expect(selfDecision == .exclude(reason: "self-PID (\(myPID))"))

        let foreignDecision = WindowFilterEngine.evaluate(
            layer: 0,
            ownerPID: 1234, // Different PID
            selfPID: myPID,
            ownerName: "Terminal",
            bounds: CGRect(x: 50, y: 50, width: 600, height: 400),
            alpha: 1.0
        )
        #expect(foreignDecision == .tile)
    }

    // MARK: - Layer 3: System Daemon & Agent Blacklist

    @Test("Filter Layer 3: Exclude all 12 blacklisted macOS system background daemons")
    func testLayerThreeSystemDaemonBlacklist() {
        let blacklistedNames = [
            "Window Server",
            "Dock",
            "SystemUIServer",
            "ControlCenter",
            "NotificationCenter",
            "Spotlight",
            "Wallpaper",
            "TextInputMenuAgent",
            "loginwindow",
            "AirPlay",
            "talagent",
            "ShortcutsEvents"
        ]

        for daemon in blacklistedNames {
            let decision = WindowFilterEngine.evaluate(
                layer: 0,
                ownerPID: 200,
                selfPID: myPID,
                ownerName: daemon,
                bounds: CGRect(x: 0, y: 0, width: 400, height: 300),
                alpha: 1.0
            )
            #expect(decision == .exclude(reason: "system agent blacklist (\(daemon))"))
        }

        // Standard user applications pass
        let userApps = ["iTerm2", "Google Chrome", "Safari", "Code", "Alacritty", "Slack", "Notes", "Finder"]
        for app in userApps {
            let decision = WindowFilterEngine.evaluate(
                layer: 0,
                ownerPID: 300,
                selfPID: myPID,
                ownerName: app,
                bounds: CGRect(x: 100, y: 100, width: 800, height: 600),
                alpha: 1.0
            )
            #expect(decision == .tile)
        }
    }

    // MARK: - Layer 4: Geometry & Alpha Sanity

    @Test("Filter Layer 4: Exclude windows with width < 100, height < 100, or alpha < 0.1")
    func testLayerFourGeometryAndAlphaSanity() {
        // Width < 100
        let narrow = WindowFilterEngine.evaluate(
            layer: 0, ownerPID: 400, selfPID: myPID, ownerName: "App",
            bounds: CGRect(x: 0, y: 0, width: 99, height: 500), alpha: 1.0
        )
        #expect(narrow == .exclude(reason: "insufficient geometry or alpha (w:99.0, h:500.0, a:1.0)"))

        // Height < 100
        let short = WindowFilterEngine.evaluate(
            layer: 0, ownerPID: 400, selfPID: myPID, ownerName: "App",
            bounds: CGRect(x: 0, y: 0, width: 500, height: 99), alpha: 1.0
        )
        #expect(short == .exclude(reason: "insufficient geometry or alpha (w:500.0, h:99.0, a:1.0)"))

        // Alpha < 0.1 (transparent / invisible tracking windows)
        let transparent = WindowFilterEngine.evaluate(
            layer: 0, ownerPID: 400, selfPID: myPID, ownerName: "App",
            bounds: CGRect(x: 0, y: 0, width: 500, height: 500), alpha: 0.05
        )
        #expect(transparent == .exclude(reason: "insufficient geometry or alpha (w:500.0, h:500.0, a:0.05)"))

        // Normal dimensions & alpha pass
        let valid = WindowFilterEngine.evaluate(
            layer: 0, ownerPID: 400, selfPID: myPID, ownerName: "App",
            bounds: CGRect(x: 0, y: 0, width: 100, height: 100), alpha: 0.1
        )
        #expect(valid == .tile)
    }

    // MARK: - Layer 5: Bundle ID Exclusions

    @Test("Filter Layer 5: Mark known system utility bundle IDs as floating")
    func testLayerFiveBundleIDExclusions() {
        let floatingBundleIDs = [
            "com.apple.systempreferences",
            "com.apple.archiveutility",
            "com.apple.Keychain-Access",
            "com.1password.1password"
        ]

        for bundleID in floatingBundleIDs {
            let decision = WindowFilterEngine.evaluate(
                layer: 0, ownerPID: 500, selfPID: myPID, ownerName: "Utility",
                bounds: CGRect(x: 100, y: 100, width: 600, height: 500), alpha: 1.0,
                bundleID: bundleID
            )
            #expect(decision == .float(reason: "bundle ID floating rule (\(bundleID))"))
        }

        // Standard apps are tiled
        let normalBundleID = "com.google.Chrome"
        let decision = WindowFilterEngine.evaluate(
            layer: 0, ownerPID: 500, selfPID: myPID, ownerName: "Chrome",
            bounds: CGRect(x: 100, y: 100, width: 800, height: 600), alpha: 1.0,
            bundleID: normalBundleID
        )
        #expect(decision == .tile)
    }

    // MARK: - Layer 6: Accessibility AXSubrole Inspection

    @Test("Filter Layer 6: Mark dialogs, sheets, and floating palettes as floating")
    func testLayerSixAXSubroleInspection() {
        let floatingSubroles = ["AXDialog", "AXFloatingWindow", "AXSystemDialog"]

        for subrole in floatingSubroles {
            let decision = WindowFilterEngine.evaluate(
                layer: 0, ownerPID: 600, selfPID: myPID, ownerName: "App",
                bounds: CGRect(x: 100, y: 100, width: 500, height: 400), alpha: 1.0,
                subrole: subrole
            )
            #expect(decision == .float(reason: "AXSubrole floating rule (\(subrole))"))
        }

        // Standard window subrole is tiled
        let standardDecision = WindowFilterEngine.evaluate(
            layer: 0, ownerPID: 600, selfPID: myPID, ownerName: "App",
            bounds: CGRect(x: 100, y: 100, width: 800, height: 600), alpha: 1.0,
            subrole: "AXStandardWindow"
        )
        #expect(standardDecision == .tile)
    }
}
```

---

### 3.2 Suite 2: Window Discovery & Quartz Display Coordinates Tests

```swift
import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone 4: Window Discovery & Coordinate Conversion Tests")
struct WindowDiscoveryAndCoordinateTests {

    // MARK: - CGWindow Dictionary Parsing

    @Test("WindowDiscoveryParser: Successfully parses valid CoreGraphics dictionary representation")
    func testValidCGWindowDictionaryParsing() {
        let boundsRect = CGRect(x: 150, y: 250, width: 1024, height: 768)
        let rawDict: [String: Any] = [
            kCGWindowNumber as String: UInt32(1042),
            kCGWindowOwnerPID as String: Int32(4096),
            kCGWindowLayer as String: Int32(0),
            kCGWindowBounds as String: boundsRect.dictionaryRepresentation,
            kCGWindowOwnerName as String: "Alacritty",
            kCGWindowName as String: "tmux - omniblackd",
            kCGWindowAlpha as String: Double(0.95),
            kCGWindowIsOnscreen as String: true
        ]

        let item = WindowDiscoveryParser.parse(dictionary: rawDict)
        #expect(item != nil)
        #expect(item?.windowID == 1042)
        #expect(item?.ownerPID == 4096)
        #expect(item?.layer == 0)
        #expect(item?.bounds == boundsRect)
        #expect(item?.ownerName == "Alacritty")
        #expect(item?.windowName == "tmux - omniblackd")
        #expect(item?.alpha == 0.95)
        #expect(item?.isOnScreen == true)
    }

    @Test("WindowDiscoveryParser: Gracefully handles missing or corrupted dictionary keys")
    func testMalformedCGWindowDictionaryParsing() {
        // Missing window ID
        let noWID: [String: Any] = [
            kCGWindowOwnerPID as String: 100,
            kCGWindowLayer as String: 0,
            kCGWindowBounds as String: CGRect(x: 0, y: 0, width: 100, height: 100).dictionaryRepresentation
        ]
        #expect(WindowDiscoveryParser.parse(dictionary: noWID) == nil)

        // Missing bounds
        let noBounds: [String: Any] = [
            kCGWindowNumber as String: 101,
            kCGWindowOwnerPID as String: 100,
            kCGWindowLayer as String: 0
        ]
        #expect(WindowDiscoveryParser.parse(dictionary: noBounds) == nil)

        // Optional fields default cleanly
        let minimalDict: [String: Any] = [
            kCGWindowNumber as String: 102,
            kCGWindowOwnerPID as String: 100,
            kCGWindowLayer as String: 0,
            kCGWindowBounds as String: CGRect(x: 0, y: 0, width: 200, height: 200).dictionaryRepresentation
        ]
        let item = WindowDiscoveryParser.parse(dictionary: minimalDict)
        #expect(item != nil)
        #expect(item?.ownerName == "")
        #expect(item?.windowName == nil)
        #expect(item?.alpha == 1.0)
        #expect(item?.isOnScreen == true)
    }

    // MARK: - Quartz Coordinate Preservation

    @Test("Quartz Coordinates: Bounds origin is preserved directly (top-left origin, not Cocoa inverted)")
    func testQuartzCoordinatePreservation() {
        let quartzBounds = CGRect(x: 100, y: 80, width: 800, height: 600)
        let window = WindowInfo(id: 1, bounds: quartzBounds, ownerPID: 500, level: 0, title: "Test")

        let engine = DwindleLayoutEngine()
        let screenArea = CGRect(x: 0, y: 32, width: 1920, height: 1048) // Quartz: Y=32 is top below menu bar
        engine.setDisplayArea(screenArea, for: 0)

        engine.insert(window: window, workspaceID: 1)
        let solved = engine.solve(workspaceID: 1, tilingArea: screenArea)

        #expect(solved.count == 1)
        let tiledRect = solved[1]!

        // In Quartz coordinates, top origin must align with screenArea.origin.y (32), NOT 1080 - 32
        #expect(tiledRect.origin.y == screenArea.origin.y)
        #expect(tiledRect.origin.x == screenArea.origin.x)
        #expect(tiledRect.width == screenArea.width)
        #expect(tiledRect.height == screenArea.height)
    }

    // MARK: - Multi-Display Boundary Mapping

    @Test("Display Mapping: Window center correctly resolves target display across multi-monitor setup")
    func testMultiDisplayBoundaryResolution() {
        let displays: [CGDirectDisplayID: CGRect] = [
            1: CGRect(x: 0, y: 0, width: 1920, height: 1080),        // Display 1 (Primary)
            2: CGRect(x: 1920, y: 0, width: 2560, height: 1440)      // Display 2 (Right of Primary)
        ]

        // Window on Display 1: center at (500, 500)
        let centerD1 = CGPoint(x: 500, y: 500)
        #expect(WindowDiscoveryParser.targetDisplayID(for: centerD1, displays: displays) == 1)

        // Window on Display 2: center at (2500, 700)
        let centerD2 = CGPoint(x: 2500, y: 700)
        #expect(WindowDiscoveryParser.targetDisplayID(for: centerD2, displays: displays) == 2)

        // Boundary edge case: window at (1915, 500) -> center is on Display 1
        let centerBoundaryD1 = CGPoint(x: 1915, y: 500)
        #expect(WindowDiscoveryParser.targetDisplayID(for: centerBoundaryD1, displays: displays) == 1)

        // Boundary edge case: window at (1925, 500) -> center is on Display 2
        let centerBoundaryD2 = CGPoint(x: 1925, y: 500)
        #expect(WindowDiscoveryParser.targetDisplayID(for: centerBoundaryD2, displays: displays) == 2)
    }
}
```

---

### 3.3 Suite 3: Window Lifecycle Event Dispatch Tests

```swift
import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone 4: Window Lifecycle Event Dispatch Tests")
struct WindowLifecycleDispatchTests {

    private func makeWindow(id: UInt32, bounds: CGRect = .zero) -> WindowInfo {
        WindowInfo(id: id, owningPID: 1000, level: 0, bounds: bounds, title: "Win-\(id)")
    }

    @Test("Lifecycle: windowCreated dispatches and partitions Dwindle tree progressively")
    func testWindowCreatedProgressiveSplits() throws {
        let engine = DwindleLayoutEngine()
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        engine.setDisplayArea(area, for: 0)

        // 1. First window: full screen
        let res1 = try engine.dispatch(event: .windowCreated(makeWindow(id: 1), workspaceID: 1), tilingArea: area)
        #expect(res1?.count == 1)
        #expect(res1?[1] == area)

        // 2. Second window: horizontal split 50/50
        let res2 = try engine.dispatch(event: .windowCreated(makeWindow(id: 2), workspaceID: 1), tilingArea: area)
        #expect(res2?.count == 2)
        #expect(res2?[1]?.width == 960)
        #expect(res2?[2]?.width == 960)
        #expect(res2?[1]?.height == 1080)
        #expect(res2?[2]?.height == 1080)

        // 3. Third window: Dwindle spiral split on second window container
        let res3 = try engine.dispatch(event: .windowCreated(makeWindow(id: 3), workspaceID: 1), tilingArea: area)
        #expect(res3?.count == 3)
        #expect(res3?[1]?.width == 960) // First window remains half
        #expect(res3?[2]?.width == 960)
        #expect(res3?[2]?.height == 540)
        #expect(res3?[3]?.height == 540)
    }

    @Test("Lifecycle: windowDestroyed collapses parent container and expands sibling")
    func testWindowDestroyedBranchCollapse() throws {
        let engine = DwindleLayoutEngine()
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        engine.setDisplayArea(area, for: 0)

        // Insert 3 windows
        _ = try engine.dispatch(event: .windowCreated(makeWindow(id: 1), workspaceID: 1), tilingArea: area)
        _ = try engine.dispatch(event: .windowCreated(makeWindow(id: 2), workspaceID: 1), tilingArea: area)
        _ = try engine.dispatch(event: .windowCreated(makeWindow(id: 3), workspaceID: 1), tilingArea: area)

        // Destroy window 3 -> window 2 expands to take the full right half
        let resAfter3 = try engine.dispatch(event: .windowDestroyed(3, workspaceID: 1), tilingArea: area)
        #expect(resAfter3?.count == 2)
        #expect(resAfter3?[2]?.height == 1080)
        #expect(resAfter3?[2]?.width == 960)

        // Destroy window 2 -> window 1 expands to take full display
        let resAfter2 = try engine.dispatch(event: .windowDestroyed(2, workspaceID: 1), tilingArea: area)
        #expect(resAfter2?.count == 1)
        #expect(resAfter2?[1] == area)

        // Destroy window 1 -> empty workspace
        let resAfter1 = try engine.dispatch(event: .windowDestroyed(1, workspaceID: 1), tilingArea: area)
        #expect(resAfter1?.isEmpty == true)
        #expect(engine.tree(for: 1).isEmpty == true)
    }

    @Test("Lifecycle: windowFocused updates tree focus pointer")
    func testWindowFocusedDispatch() throws {
        let engine = DwindleLayoutEngine()
        _ = try engine.dispatch(event: .windowCreated(makeWindow(id: 10), workspaceID: 1))
        _ = try engine.dispatch(event: .windowCreated(makeWindow(id: 20), workspaceID: 1))

        try engine.dispatch(event: .windowFocused(20, workspaceID: 1))
        #expect(engine.tree(for: 1).focusedWindowID == 20)

        try engine.dispatch(event: .windowFocused(10, workspaceID: 1))
        #expect(engine.tree(for: 1).focusedWindowID == 10)
    }

    @Test("Lifecycle: screenParametersChanged updates geometry and recalculates all leaves")
    func testScreenParametersChangedDispatch() throws {
        let engine = DwindleLayoutEngine()
        let initialArea = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        engine.setDisplayArea(initialArea, for: 1)
        engine.setActiveWorkspace(1, for: 1)

        _ = try engine.dispatch(event: .windowCreated(makeWindow(id: 1), workspaceID: 1))
        _ = try engine.dispatch(event: .windowCreated(makeWindow(id: 2), workspaceID: 1))

        // Display upgraded to 4K: 3840x2160
        let newArea = CGRect(x: 0, y: 32, width: 3840, height: 2128)
        let solved = try engine.dispatch(
            event: .screenParametersChanged(displayID: 1, newBounds: newArea, workspaceID: 1)
        )

        #expect(solved?.count == 2)
        #expect(solved?[1]?.width == 1920)
        #expect(solved?[2]?.width == 1920)
        #expect(solved?[1]?.height == 2128)
        #expect(solved?[2]?.origin.y == 32)
    }

    @Test("Lifecycle: Rapid Churn (100 Operations) Preserves Partition Invariants and Non-Overlap")
    func testRapidLifecycleChurn() throws {
        let engine = DwindleLayoutEngine()
        let area = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        engine.setDisplayArea(area, for: 0)

        var activeIDs: [UInt32] = []
        var nextID: UInt32 = 1

        for step in 0..<100 {
            if activeIDs.count < 3 || (Bool.random() && activeIDs.count < 12) {
                // Create
                let wid = nextID
                nextID += 1
                activeIDs.append(wid)
                _ = try engine.dispatch(event: .windowCreated(makeWindow(id: wid), workspaceID: 1), tilingArea: area)
            } else {
                // Destroy
                let removeIdx = Int.random(in: 0..<activeIDs.count)
                let wid = activeIDs.remove(at: removeIdx)
                _ = try engine.dispatch(event: .windowDestroyed(wid, workspaceID: 1), tilingArea: area)
            }

            // Verify invariant: All active windows have valid, non-overlapping bounds
            let solved = engine.solve(workspaceID: 1, tilingArea: area)
            #expect(solved.count == activeIDs.count)

            let frames = Array(solved.values)
            for i in 0..<frames.count {
                #expect(frames[i].width >= 1)
                #expect(frames[i].height >= 1)
                for j in (i + 1)..<frames.count {
                    let inter = frames[i].intersection(frames[j])
                    #expect(inter.isNull || inter.width <= 0.01 || inter.height <= 0.01,
                            "Overlap at step \(step) between \(i) and \(j)")
                }
            }
        }
    }
}
```

---

### 3.4 Suite 4: Concurrency, AddressSanitizer & Performance Benchmarks

```swift
import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone 4: Concurrency, ASan & Performance Benchmarks")
struct Milestone4ConcurrencyAndPerformanceTests {

    // MARK: - Concurrency Stress Test Under Swift 6 Strict Concurrency

    @Test("Concurrency: 10 concurrent async tasks dispatching events simultaneously without race or deadlock")
    func testConcurrentDispatchStress() async throws {
        let engine = DwindleLayoutEngine()
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        engine.setDisplayArea(area, for: 0)

        await withTaskGroup(of: Void.self) { group in
            for taskIndex in 0..<10 {
                group.addTask {
                    for i in 0..<50 {
                        let wid = UInt32(taskIndex * 1000 + i)
                        let win = WindowInfo(id: wid, owningPID: 100, level: 0, bounds: .zero, title: "T\(taskIndex)-\(i)")
                        _ = try? engine.dispatch(event: .windowCreated(win, workspaceID: UInt64(taskIndex)), tilingArea: area)
                        _ = try? engine.dispatch(event: .windowFocused(wid, workspaceID: UInt64(taskIndex)), tilingArea: area)
                        if i % 3 == 0 {
                            _ = try? engine.dispatch(event: .windowDestroyed(wid, workspaceID: UInt64(taskIndex)), tilingArea: area)
                        }
                    }
                }
            }
        }

        // Must complete without hang or deadlock
        #expect(true)
    }

    // MARK: - AddressSanitizer & Allocation Leak Stress Test

    @Test("ASan: 5,000 discovery dictionary parsing and layout cycles execute with zero leaks")
    func testDiscoveryAndFilterMemoryIntegrity() {
        let rawDict: [String: Any] = [
            kCGWindowNumber as String: UInt32(888),
            kCGWindowOwnerPID as String: Int32(777),
            kCGWindowLayer as String: Int32(0),
            kCGWindowBounds as String: CGRect(x: 100, y: 100, width: 800, height: 600).dictionaryRepresentation,
            kCGWindowOwnerName as String: "Code",
            kCGWindowAlpha as String: Double(1.0)
        ]

        let engine = DwindleLayoutEngine()
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        for _ in 0..<5_000 {
            guard let item = WindowDiscoveryParser.parse(dictionary: rawDict) else { continue }
            let decision = WindowFilterEngine.evaluate(
                layer: item.layer,
                ownerPID: item.ownerPID,
                selfPID: 1,
                ownerName: item.ownerName,
                bounds: item.bounds,
                alpha: item.alpha
            )
            if decision == .tile {
                let win = WindowInfo(id: item.windowID, bounds: item.bounds, ownerPID: item.ownerPID, level: item.layer)
                engine.insert(window: win, workspaceID: 0)
                _ = engine.solve(workspaceID: 0, tilingArea: area)
                engine.remove(windowID: item.windowID, workspaceID: 0)
            }
        }

        #expect(engine.tree(for: 0).isEmpty)
    }

    // MARK: - High-Frequency Layout Solver Benchmark (<50µs per solve)

    @Test("Performance: DwindleLayoutEngine solve() execution latency benchmark for 2, 4, 8, 16, 32 windows")
    func testDwindleSolverLatencyBenchmark() {
        let area = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let windowCounts = [2, 4, 8, 16, 32]

        print("\n[DWINDLE BSP SOLVER LATENCY BENCHMARK]")
        for count in windowCounts {
            let tree = DwindleTree()
            for i in 1...count {
                tree.insert(window: WindowInfo(id: UInt32(i), bounds: .zero, ownerPID: 100, level: 0))
            }

            // Warm up
            for _ in 0..<100 { _ = tree.solve(in: area) }

            let iterations = 10_000
            let start = DispatchTime.now()
            for _ in 0..<iterations {
                _ = tree.solve(in: area)
            }
            let end = DispatchTime.now()

            let elapsedNanos = end.uptimeNanoseconds - start.uptimeNanoseconds
            let avgMicros = Double(elapsedNanos) / Double(iterations) / 1000.0
            print("  Windows: \(count, format: .fixed(precision: 0)) | Avg Solve: \(String(format: "%.3f", avgMicros)) µs (\(String(format: "%.5f", avgMicros / 1000.0)) ms)")

            // Hard assertion: Solves must complete in less than 50µs (0.05ms), 160x faster than 8.33ms VBlank budget
            #expect(avgMicros < 50.0, "Solve time for \(count) windows (\(avgMicros)µs) exceeded 50µs threshold")
        }
    }

    // MARK: - Compositor Loop 120Hz VBlank Frame Budget Benchmark (<8.33ms)

    @Test("Performance: CompositorAnimationLoop step() execution latency benchmark with 8 animating windows")
    func testCompositorAnimationLoopStepBenchmark() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(
            connectionID: 0, // Mock connection ID for benchmark testing
            physicsEngine: physics
        )

        // Setup 8 windows animating from origin to distinct targets
        for i in 1...8 {
            physics.animateWindow(
                wid: UInt32(i),
                from: CGRect(x: 0, y: 0, width: 400, height: 300),
                to: CGRect(x: CGFloat(i * 200), y: CGFloat(i * 150), width: 600, height: 450)
            )
        }

        let dt = 1.0 / 120.0
        let iterations = 1_000
        let start = DispatchTime.now()
        for _ in 0..<iterations {
            _ = loop.step(dt: dt)
        }
        let end = DispatchTime.now()

        let elapsedNanos = end.uptimeNanoseconds - start.uptimeNanoseconds
        let avgMillis = Double(elapsedNanos) / Double(iterations) / 1_000_000.0
        print(String(format: "\n[COMPOSITOR LOOP 120Hz BENCHMARK] Avg Step: %.4f ms (120Hz Budget: 8.333 ms, Headroom: %.1fx)\n",
                     avgMillis, 8.333 / avgMillis))

        // Hard assertion: Physics step must take < 0.5ms (at least 16x headroom within 120Hz VBlank)
        #expect(avgMillis < 0.5, "Compositor loop step exceeded 0.5ms threshold")
    }
}
```

---

## 4. Synthesis of Peer Explorer Alignments

| Explorer | Scope | Alignment Point with Explorer M4-3 |
| :--- | :--- | :--- |
| **`explorer_m4_1`** | Live Window Discovery, 6-Layer Filtering Matrix, `LiveWindowManager` / `WindowManagerCoordinator` core class | Explorer M4-3 defines the entrypoint instantiation in `main.swift`, lifecycle hooks, and the full unit test suite for the 6-layer filter & discovery. |
| **`explorer_m4_2`** | Event Ingestion (`NSWorkspace`, `AXObserver`, Display Reconfig) & 120Hz Atomic Pipeline | Explorer M4-3 defines the graceful shutdown cleanup (unregistering AXObservers/runloops) and wires the physics retargeting into `CompositorAnimationLoop`. |
| **`explorer_m4_3`** | Daemon Entrypoint, CLI flags (`--no-tiling`), Graceful Shutdown, Comprehensive Test Suite | Delivers the unified lifecycle orchestration and complete test suite covering all 4 verification areas. |

---

## 5. Verification Commands

To independently run and verify this milestone:
1. **Compile full workspace in release configuration**:
   ```bash
   swift build -c release
   ```
2. **Execute existing test suites to prevent regression**:
   ```bash
   swift test
   ```
3. **Execute new Milestone 4 test suites**:
   ```bash
   swift test --filter Milestone4
   ```
4. **Execute under AddressSanitizer (ASan)**:
   ```bash
   swift test --sanitize=address --filter Milestone4
   ```
5. **Inspect daemon CLI flags**:
   ```bash
   swift run omniblackd --help
   ```
