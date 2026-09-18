import Foundation
import AppKit
import CoreGraphics
import OmniBridge
import OmniCore
import OmniUI

// MARK: - CLI Configuration & Flags

struct CLIConfig {
    var checkEnvOnly: Bool = false
    var dryRun: Bool = false
    var enableMachDummy: Bool = true
    var enableUniversalOwner: Bool = true
    var enableDesktopShell: Bool = false
    var enableStatusBar: Bool = false
    var enableBorders: Bool = true
    var enableCompositor: Bool = true
    var simulateOwner: Bool = false
    var jsonOutput: Bool = false
    var testOverview: String? = nil // "open", "close", "toggle"
    var simulatedGesture: (direction: GestureDirection, distance: Double)? = nil
    var borderColorHex: String? = nil
    var borderWidth: CGFloat? = nil
    var borderRadius: CGFloat? = nil
    var followSystemAXBorders: Bool = false
    var singleBorderOnly: Bool = true
    var runWatchdog: Bool = false
    var restoreDockImmediately: Bool = false
}

func parseArguments() -> CLIConfig {
    var config = CLIConfig()
    let args = CommandLine.arguments
    var i = 1

    while i < args.count {
        let arg = args[i]
        switch arg {
        case "watchdog", "--watchdog":
            config.runWatchdog = true
        case "--restore-dock":
            config.restoreDockImmediately = true
        case "--check-env":
            config.checkEnvOnly = true
        case "--dry-run":
            config.dryRun = true
        case "--no-mach-dummy":
            config.enableMachDummy = false
        case "--no-universal-owner":
            config.enableUniversalOwner = false
        case "--desktop-shell":
            config.enableDesktopShell = true
        case "--status-bar":
            config.enableStatusBar = true
        case "--no-borders":
            config.enableBorders = false
        case "--border-color":
            if i + 1 < args.count {
                config.borderColorHex = args[i + 1]
                i += 1
            } else {
                fputs("[!] --border-color requires hex string (e.g. '#33D17A')\n", stderr)
                exit(1)
            }
        case "--border-width":
            if i + 1 < args.count, let w = Double(args[i + 1]) {
                config.borderWidth = CGFloat(w)
                i += 1
            } else {
                fputs("[!] --border-width requires numeric value in points\n", stderr)
                exit(1)
            }
        case "--border-radius":
            if i + 1 < args.count, let r = Double(args[i + 1]) {
                config.borderRadius = CGFloat(r)
                i += 1
            } else {
                fputs("[!] --border-radius requires numeric value in points\n", stderr)
                exit(1)
            }
        case "--border-follow-system-ax":
            config.followSystemAXBorders = true
        case "--multi-border":
            config.singleBorderOnly = false
        case "--no-compositor":
            config.enableCompositor = false
        case "--simulate-owner":
            config.simulateOwner = true
        case "--json":
            config.jsonOutput = true
        case "--overview-toggle":
            config.testOverview = "toggle"
        case "--overview-open":
            config.testOverview = "open"
        case "--overview-close":
            config.testOverview = "close"
        case "--simulate-gesture":
            if i + 2 < args.count {
                let dirStr = args[i + 1]
                let distStr = args[i + 2]
                if let dir = GestureDirection(rawValue: dirStr), let dist = Double(distStr) {
                    config.simulatedGesture = (dir, dist)
                } else {
                    fputs("[!] Invalid gesture arguments: \(dirStr) \(distStr)\n", stderr)
                    exit(1)
                }
                i += 2
            } else {
                fputs("[!] --simulate-gesture requires <direction> <distance>\n", stderr)
                exit(1)
            }
        case "-h", "--help":
            printUsage()
            exit(0)
        case "-v", "--version":
            print("omniblackd 0.1.0 — Standalone macOS Tiling Window Manager & Desktop Shell")
            exit(0)
        default:
            fputs("[!] Unknown option: \(arg)\n", stderr)
            printUsage()
            exit(1)
        }
        i += 1
    }
    return config
}

func printUsage() {
    print("""
    Usage: omniblackd [OPTIONS]

    OmniBlack — Standalone macOS Tiling Window Manager & Universal Owner Desktop Shell
    (The Hyprland of macOS)

    Options:
      watchdog, --watchdog     Run in supervisor watchdog mode, monitoring omniblackd and protecting against crashes.
      --restore-dock           Trigger immediate Apple Dock restoration and exit.
      --check-env              Inspect host environment (SIP, AMFI, Dock status, TCC) and exit.
      --dry-run                Perform startup initialization without claiming Universal Owner.
      --no-mach-dummy          Disable Mach IPC dummy responder for com.apple.dock.server.
      --no-universal-owner     Skip claiming SLSSetUniversalOwner.
      --no-compositor          Disable 120Hz VBlank compositor animation loop.
      --desktop-shell          Spawn native dark desktop wallpaper window at kCGDesktopWindowLevel.
      --status-bar             Launch minimalist status bar at kCGStatusWindowLevel.
      --no-borders             Disable native CALayer.rimColor hardware borders.
      --border-color <hex>     Set focused border color in hex (default: #33D17A emerald).
      --border-width <pt>      Set border rim width in points (default: 2.5).
      --border-radius <pt>     Set border corner radius in points (default: 10.0).
      --border-follow-system-ax Synchronize with macOS Accessibility 'Show Borders' (AXShowBorders).
      --multi-border           Enable borders on all windows simultaneously (legacy multi-border mode).
      --simulate-owner         Simulate Universal Owner state without kernel entitlement.
      --overview-toggle        Demonstrate Mission Control overview toggle animation and exit.
      --overview-open          Demonstrate Mission Control overview open animation and exit.
      --overview-close         Demonstrate Mission Control overview close animation and exit.
      --simulate-gesture <dir> <dist>
                               Simulate trackpad swipe gesture (e.g. swipe-up 300, swipe-left 400).
      --json                   Format check-env output as structured JSON.
      -v, --version            Display version information and exit.
      -h, --help               Display this help text and exit.
    """)
}

// MARK: - Main Execution

let config = parseArguments()

if config.restoreDockImmediately {
    print("==> Triggering emergency Apple Dock restoration...")
    let ok = FailSafeRecovery.restoreAppleDock(dryRun: config.dryRun)
    if ok {
        print("[+] Apple Dock restoration command issued successfully.")
        exit(0)
    } else {
        fputs("[-] Failed to execute Apple Dock restoration.\n", stderr)
        exit(1)
    }
}

if config.runWatchdog {
    let daemonPath = Bundle.main.executablePath ?? CommandLine.arguments[0]
    let daemonArgs = CommandLine.arguments.filter { $0 != "watchdog" && $0 != "--watchdog" }.dropFirst()
    let supervisor = WatchdogSupervisor(config: WatchdogConfig(
        daemonPath: daemonPath,
        daemonArguments: Array(daemonArgs),
        restoreDockOnAbnormalExit: true,
        dryRun: config.dryRun
    ))
    print("[*] Starting omniblackd in resilient watchdog supervisor mode...")

    let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    sigintSource.setEventHandler {
        print("\n[*] Watchdog received SIGINT. Initiating clean daemon shutdown...")
        Task {
            await supervisor.requestCleanShutdown()
        }
    }
    signal(SIGINT, SIG_IGN)
    sigintSource.resume()

    let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    sigtermSource.setEventHandler {
        print("\n[*] Watchdog received SIGTERM. Initiating clean daemon shutdown...")
        Task {
            await supervisor.requestCleanShutdown()
        }
    }
    signal(SIGTERM, SIG_IGN)
    sigtermSource.resume()

    Task {
        let code = await supervisor.runSupervisorLoop()
        exit(code)
    }
    dispatchMain()
}

let connection = WindowServerConnection.current
let sipStatus = SIPStatus.current(connection: connection)

if config.checkEnvOnly {
    if config.jsonOutput {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(sipStatus), let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    } else {
        print("================================================================================")
        print("                  OmniBlack Environment Diagnostics                             ")
        print("================================================================================")
        print("Connection ID:        \(connection.connectionID) (Active: \(connection.isActive))")
        print("System Integrity:     \(sipStatus.sipEnabled ? "ENABLED (Standard macOS)" : "DISABLED (Permissive)")")
        print("AMFI Relaxed:         \(sipStatus.amfiRelaxed ? "YES (amfi_get_out_of_my_way=1)" : "NO")")
        print("Universal Owner:      \(sipStatus.isUniversalOwner ? "CLAIMED" : "UNCLAIMED")")
        print("Accessibility TCC:    \(sipStatus.accessibilityGranted ? "AUTHORIZED" : "NOT AUTHORIZED")")
        print("Operational Mode:     \(sipStatus.mode)")
        print("Hardware Rims API:    \(omniwm_layer_border_available() ? "AVAILABLE (CALayer.rimColor)" : "UNAVAILABLE (Fallback)")")
        print("================================================================================")
    }
    exit(0)
}

print("""
   ____                  _ ____  _            _
  / __ \\____ ___  ____  (_) __ )| |          | |
 / / / / __ `__ \\/ __ \\/ / __  || |          | |
/ /_/ / / / / / / / / / / /_/ / | |___  _   _| |
\\____/_/ /_/ /_/_/ /_/_/_____/  |_____/(_) (_)_|

OmniBlack daemon starting... [CID: \(connection.connectionID)]
Operational Mode: \(sipStatus.mode)
""")

// 1. Start Mach IPC Dummy Responder
let machServer = MachDockServer()
if config.enableMachDummy && !config.dryRun {
    print("[*] Starting Mach IPC dummy responder for '\(machServer.serviceName)'...")
    Task {
        do {
            try await machServer.start()
            print("[+] Mach IPC dummy responder listening on port: \(await machServer.serverPort)")
        } catch {
            print("[-] Mach IPC dummy responder failed: \(error)")
        }
    }
}

// 2. Claim Universal Ownership
let authenticator = WindowServerAuthenticator(connection: connection)
if config.enableUniversalOwner && !config.dryRun {
    print("[*] Attempting to register as WindowServer Universal Owner...")
    let result = authenticator.claimUniversalOwner()
    switch result {
    case .success:
        print("[+] Successfully claimed Universal Ownership! OmniBlack is now primary display owner.")
    case .failure(let err):
        print("[-] Universal Owner registration: \(err)")
        if !config.simulateOwner {
            print("[i] To claim Universal Ownership, ensure SIP is disabled and amfi_get_out_of_my_way=1 is set.")
        }
    }
}

// 3. Initialize Overview, Workspace, and Gesture Engines
let overviewEngine = OverviewLayoutEngine()
let workspaceCoordinator = WorkspaceSwipeCoordinator()
let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
let compositorLoop = CompositorAnimationLoop(
    connectionID: connection.connectionID,
    physicsEngine: physics,
    overviewEngine: overviewEngine,
    workspaceCoordinator: workspaceCoordinator
)

// Handle Overview Demonstration Commands
if let testMode = config.testOverview {
    print("[*] Running Mission Control overview demonstration (mode: \(testMode))...")
    // Register 4 mock windows
    overviewEngine.registerWindow(windowID: 1, closedFrame: CGRect(x: 50, y: 50, width: 800, height: 500), title: "Terminal", appName: "com.apple.Terminal")
    overviewEngine.registerWindow(windowID: 2, closedFrame: CGRect(x: 900, y: 50, width: 950, height: 500), title: "Editor", appName: "com.microsoft.VSCode")
    overviewEngine.registerWindow(windowID: 3, closedFrame: CGRect(x: 50, y: 600, width: 900, height: 420), title: "Browser", appName: "com.google.Chrome")
    overviewEngine.registerWindow(windowID: 4, closedFrame: CGRect(x: 1000, y: 600, width: 850, height: 420), title: "Music", appName: "com.apple.Music")

    if testMode == "open" || testMode == "toggle" {
        overviewEngine.openOverview()
    } else {
        overviewEngine.closeOverview()
    }

    var frameCount = 0
    let dt = 1.0 / 120.0
    while frameCount < 60 {
        let stepRes = overviewEngine.step(dt: dt)
        if frameCount % 12 == 0 {
            print(String(format: "  Frame %02d (t=%.3fs): Progress=%.3f, SpacesBarH=%.1f pt, WindowsAnimating=%d",
                         frameCount, Double(frameCount) * dt, overviewEngine.currentProgress, stepRes.spacesBarFrame.height, stepRes.frames.count))
        }
        if stepRes.isSettled {
            print(String(format: "[+] Overview settled cleanly at frame %d (Progress=%.3f, SpacesBarH=%.1f pt).",
                         frameCount, overviewEngine.currentProgress, stepRes.spacesBarFrame.height))
            break
        }
        frameCount += 1
    }
    exit(0)
}

// Handle Simulated Gesture
if let gesture = config.simulatedGesture {
    print("[*] Simulating trackpad gesture: \(gesture.direction.rawValue) distance=\(gesture.distance) pt...")
    gestureEngine.simulateGesture(direction: gesture.direction, distance: gesture.distance)
    print(String(format: "[+] Gesture simulation complete. Overview progress=%.3f, Active mode=%@",
                 overviewEngine.currentProgress, String(describing: gestureEngine.activeMode)))
    exit(0)
}

print("[+] Hyprland-style spring physics engine initialized (120Hz/ProMotion ready).")
if config.enableCompositor {
    if compositorLoop.start() {
        print("[+] 120Hz VBlank CompositorAnimationLoop running.")
    } else {
        print("[i] CompositorAnimationLoop running in dispatch software fallback.")
    }
}

// 4. Register for System Gestures
if connection.connectionID > 0 {
    let gestStatus = OmniBridge_RegisterForSystemGestures(connection.connectionID, 0, 0xFFFFFFFF)
    if gestStatus == .success {
        print("[+] Registered for WindowServer system gestures via SkyLight.")
    } else {
        print("[-] SkyLight system gestures registration: status \(gestStatus.rawValue) (using MultiTouch fallback).")
    }
}

// 5. Setup UI Subsystems (Hardware Borders, Desktop Shell, Status Bar)
var desktopShellManager: DesktopShellManager?
var statusBarWindow: StatusBarWindow?
var borderManager: HardwareBorderManager?

let hasInteractiveUI = config.enableDesktopShell || config.enableStatusBar || config.enableBorders

if hasInteractiveUI {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
}

if config.enableBorders {
    print("[*] Initializing Native Hardware Borders...")
    let initialFocusedColor: CGColor
    if let hex = config.borderColorHex, let customColor = CGColor.parseHex(hex) {
        initialFocusedColor = customColor
    } else {
        initialFocusedColor = HardwareBorderView.defaultFocusedColor
    }

    let initialWidth = config.borderWidth ?? HardwareBorderView.defaultRimWidth
    let initialRadius = config.borderRadius ?? HardwareBorderView.defaultCornerRadius

    let bm = HardwareBorderManager(
        connectionID: connection.connectionID,
        cornerRadius: initialRadius,
        rimWidth: initialWidth,
        focusedColor: initialFocusedColor,
        singleBorderOnly: config.singleBorderOnly,
        followSystemAXShowBorders: config.followSystemAXBorders
    )
    bm.startTrackingFocus()
    borderManager = bm
    let modeStr = config.singleBorderOnly ? "single active window only (zero background overhead)" : "all windows (multi-border)"
    print("[+] Hardware borders active: width=\(initialWidth)pt, radius=\(initialRadius)pt, mode=\(modeStr).")
    if config.followSystemAXBorders {
        print("[+] Synchronizing with macOS Accessibility 'Show Borders' (AXShowBorders).")
    }
}

// 6. Setup Signal Handling
let sigSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigSource.setEventHandler {
    print("\n[*] Received SIGINT. Shutting down OmniBlack cleanly...")
    compositorLoop.stop()
    desktopShellManager?.stop()
    statusBarWindow?.stopAutoRefresh()
    borderManager?.removeAllBorders()
    borderManager?.stopTrackingFocus()
    Task {
        await machServer.stop()
        exit(0)
    }
}
signal(SIGINT, SIG_IGN)
sigSource.resume()

// 7. Daemon Execution Loop
if hasInteractiveUI {
    if config.enableDesktopShell {
        print("[*] Initializing OmniBlack Obsidian Desktop Shell...")
        let dsm = DesktopShellManager()
        dsm.start()
        desktopShellManager = dsm
        print("[+] Desktop shell surfaces presented across \(NSScreen.screens.count) display(s).")
    }

    if config.enableStatusBar {
        print("[*] Initializing Minimalist Status Bar...")
        if let primaryScreen = NSScreen.main ?? NSScreen.screens.first {
            let sb = StatusBarWindow(screen: primaryScreen)
            sb.orderFront(nil)
            sb.startAutoRefresh(interval: 1.0)
            statusBarWindow = sb
            print("[+] Status bar running at kCGStatusWindowLevel.")
        }
    }

    // Connect border focus changes and status bar updates
    if let bm = borderManager, let sb = statusBarWindow {
        bm.onFocusChanged = { [weak sb] wid, appName, title in
            sb?.updateFocusedWindow(title: title, appName: appName)
        }
    }

    print("[+] OmniBlack UI daemon running. Press Ctrl+C to terminate.")
    NSApplication.shared.run()
} else {
    print("[+] OmniBlack core daemon running with 120Hz compositor. Press Ctrl+C to terminate.")
    RunLoop.main.run()
}
