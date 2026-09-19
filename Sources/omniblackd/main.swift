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
    var runWatchdog: Bool = false
    var restoreDockImmediately: Bool = false
    var enableTiling: Bool = true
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
        case "--no-tiling":
            config.enableTiling = false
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
    Usage: omniblackd [COMMAND] [OPTIONS]

    OmniBlack — Standalone macOS Tiling Window Manager & Universal Owner Desktop Shell
    (The Hyprland of macOS)

    Commands:
      msg <command> [args...]  Send an IPC control message to running omniblackd daemon
                               (e.g., msg focus left, msg swap right, msg group-tab, msg get-state)

    Options:
      watchdog, --watchdog     Run in supervisor watchdog mode, monitoring omniblackd and protecting against crashes.
      --restore-dock           Trigger immediate Apple Dock restoration and exit.
      --check-env              Inspect host environment (SIP, AMFI, Dock status, TCC) and exit.
      --dry-run                Perform startup initialization without claiming Universal Owner.
      --no-mach-dummy          Disable Mach IPC dummy responder for com.apple.dock.server.
      --no-universal-owner     Skip claiming SLSSetUniversalOwner.
      --no-tiling              Disable automatic Dwindle BSP window tiling (run in floating mode).
      --no-compositor          Disable 120Hz VBlank compositor animation loop.
      --desktop-shell          Spawn native dark desktop wallpaper window at kCGDesktopWindowLevel.
      --status-bar             Launch minimalist status bar at kCGStatusWindowLevel.
      --no-borders             Disable native CALayer.rimColor hardware borders.
      --border-color <hex>     Set focused border color in hex (default: #33D17A emerald).
      --border-width <pt>      Set border rim width in points (default: 2.5).
      --border-radius <pt>     Set border corner radius in points (default: 10.0).
      --border-follow-system-ax Synchronize with macOS Accessibility 'Show Borders' (AXShowBorders).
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

// MARK: - IPC Message Client Mode (Subcommand 'msg')

func printIPCClientUsage() {
    print("""
    Usage: omniblackd msg [OPTIONS] <command> [args...]

    Send IPC control commands to the running omniblackd daemon via UNIX domain socket.

    Commands:
      focus <left|right|up|down|id>   Focus adjacent window in direction or by window ID
      swap <left|right|up|down|id>    Swap focused window with adjacent window or target ID
      move <left|right|up|down>       Move window branch in layout tree
      group-tab [direction|id]        Group focused window into tabbed container
      ungroup-tab [id]                Extract active window from tab container
      cycle-tab [next|prev]           Cycle active tab within focused tab container
      select-tab <index>              Select specific tab by 0-based index
      toggle-fullscreen [id]          Toggle fullscreen state of focused window
      toggle-floating [id]            Toggle floating state (resets HW affine scale)
      toggle-overview                 Toggle Mission Control overview grid
      get-state                       Retrieve live window manager state as JSON
      set-border [--width W] [--color HEX] [--radius R] [--enabled B]
                                      Dynamically update focused window border
      reload-config                   Hot-reload ~/.config/omniblack/config.toml
      ping                            Test IPC socket liveness

    Options:
      -s, --socket <path>             Custom socket path (default: ~/.config/omniblack/omniblack.sock)
      -t, --timeout <seconds>         Connection & read timeout in seconds (default: 2.0)
      -j, --json                      Output response formatted as JSON
      -h, --help                      Show this help message and exit
    """)
}

if CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "msg" {
    let rawArgs = Array(CommandLine.arguments.dropFirst(2))

    if rawArgs.isEmpty || rawArgs.contains("-h") || rawArgs.contains("--help") || rawArgs.first == "help" {
        printIPCClientUsage()
        exit(0)
    }

    var socketPath = IPCSocketServer.defaultSocketPath
    var timeoutSeconds: Double = 2.0
    var forceJSON = false
    var commandTokens: [String] = []

    var idx = 0
    while idx < rawArgs.count {
        let arg = rawArgs[idx]
        switch arg {
        case "-s", "--socket":
            if idx + 1 < rawArgs.count {
                socketPath = rawArgs[idx + 1]
                idx += 1
            }
        case "-t", "--timeout":
            if idx + 1 < rawArgs.count, let t = Double(rawArgs[idx + 1]) {
                timeoutSeconds = t
                idx += 1
            }
        case "-j", "--json":
            forceJSON = true
        default:
            commandTokens.append(arg)
        }
        idx += 1
    }

    if commandTokens.isEmpty {
        printIPCClientUsage()
        exit(1)
    }

    let commandStr = commandTokens.joined(separator: " ")

    do {
        let response = try IPCSocketClient.send(command: commandStr, socketPath: socketPath, timeoutSeconds: timeoutSeconds)

        // Parse JSON response to verify success/error status
        if let data = response.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {

            if let status = json["status"] as? String, status == "error" {
                let err = (json["message"] as? String) ?? (json["error"] as? String) ?? "Command failed"
                fputs("[-] Error: \(err)\n", stderr)
                exit(1)
            }
            if let rpcError = json["error"] as? [String: Any] {
                let msg = (rpcError["data"] as? String) ?? (rpcError["message"] as? String) ?? "JSON-RPC error"
                fputs("[-] Error: \(msg)\n", stderr)
                exit(1)
            }

            let primaryCommand = commandTokens.first?.lowercased().replacingOccurrences(of: "-", with: "_") ?? ""
            if forceJSON || primaryCommand == "get_state" || primaryCommand == "status" {
                if let prettyData = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]),
                   let prettyStr = String(data: prettyData, encoding: .utf8) {
                    print(prettyStr)
                } else {
                    print(response)
                }
                exit(0)
            }
        }

        print(response)
        exit(0)

    } catch let error as POSIXError {
        switch error.code {
        case .ENOENT:
            fputs("[-] Error: omniblackd socket not found at \(socketPath)\n", stderr)
            fputs("[i] Ensure omniblackd daemon is running. Start with: omniblackd\n", stderr)
        case .ECONNREFUSED:
            fputs("[-] Error: Connection refused at \(socketPath)\n", stderr)
            fputs("[i] omniblackd daemon may have stopped or socket is stale.\n", stderr)
        case .ETIMEDOUT, .EAGAIN:
            fputs("[-] Error: Request timed out after \(timeoutSeconds)s waiting for omniblackd.\n", stderr)
        default:
            fputs("[-] Error: IPC communication failed: \(error.localizedDescription) (code: \(error.code.rawValue))\n", stderr)
        }
        exit(1)
    } catch {
        fputs("[-] Error: IPC communication failed: \(error)\n", stderr)
        fputs("[i] Is omniblackd running? Check \(socketPath)\n", stderr)
        exit(1)
    }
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

// 3. Setup Configuration Watcher, Spring Physics & Dwindle BSP Live Window Manager FIRST
let configWatcher = ConfigWatcher()
configWatcher.start()
let initialOmniConfig = configWatcher.currentConfig
print("[+] Loaded configuration from \(configWatcher.configURL.path)")

let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
print("[+] Hyprland-style spring physics engine initialized (120Hz/ProMotion ready).")

var windowManager: LiveWindowManager?
var eventCoordinator: LiveEventCoordinator?

if config.enableTiling && !config.dryRun {
    print("[*] Initializing Dwindle BSP Layout Engine & Live Window Manager...")
    let dwindleEngine = DwindleLayoutEngine(settings: initialOmniConfig.dwindle.toDwindleSettings())
    var initialMatrix = WindowFilterMatrix()
    initialMatrix.floatingBundleIDs.formUnion(initialOmniConfig.rules.float)
    initialMatrix.blacklistedOwnerNames.formUnion(initialOmniConfig.rules.ignore)

    let wm = LiveWindowManager(
        engine: dwindleEngine,
        physicsEngine: physics,
        connection: connection,
        filterMatrix: initialMatrix,
        hasStatusBar: config.enableStatusBar,
        statusBarHeight: 32.0,
        menuBarHeight: 25.0
    )
    wm.refreshDisplayGeometries()

    let initialCount = wm.discoverAndTileInitialWindows(animated: false)
    print("[+] Discovered and tiled \(initialCount) active application window(s).")

    let ec = LiveEventCoordinator(windowManager: wm)
    ec.start()

    windowManager = wm
    eventCoordinator = ec
    print("[+] Live window lifecycle event listeners active (NSWorkspace & AXObserver).")
}

// 4. Initialize Overview, Workspace, and Gesture Engines
let overviewEngine = OverviewLayoutEngine()
let workspaceCoordinator = WorkspaceSwipeCoordinator()
let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
let compositorLoop = CompositorAnimationLoop(
    connectionID: connection.connectionID,
    physicsEngine: physics,
    overviewEngine: overviewEngine,
    workspaceCoordinator: workspaceCoordinator
)
let touchListener = HardwareTouchListener(gestureEngine: gestureEngine)

// Hook overviewEngine to sync live managed windows on demand
let liveWM = windowManager
overviewEngine.onWillOpen = { [weak liveWM, weak overviewEngine] in
    guard let wm = liveWM, let oe = overviewEngine else { return }
    wm.syncToOverview(engine: oe)
}

@MainActor
func prepareLiveOverview() {
    if let wm = windowManager {
        wm.syncToOverview(engine: overviewEngine)
    }
}

// 5. Handle Overview Mode (Without Mock Windows and Without Premature exit(0))
if let testMode = config.testOverview {
    print("[*] Configuring live Mission Control overview (mode: \(testMode))...")
    prepareLiveOverview()
    if testMode == "open" || testMode == "toggle" {
        overviewEngine.openOverview()
    } else if testMode == "close" {
        overviewEngine.closeOverview()
    }
    print("[+] Mission Control overview active with \(overviewEngine.windowCount) live window(s).")
}

// 6. Handle Multi-Touch Hardware Ingestion & Simulation Handling
if let gesture = config.simulatedGesture {
    print("[*] Simulating trackpad gesture: \(gesture.direction.rawValue) distance=\(gesture.distance) pt...")
    prepareLiveOverview()
    gestureEngine.simulateGesture(direction: gesture.direction, distance: gesture.distance)
    print(String(format: "[+] Gesture simulation complete. Overview progress=%.3f, Active mode=%@",
                 overviewEngine.currentProgress, String(describing: gestureEngine.activeMode)))
    exit(0)
} else {
    // Production Daemon: Start live hardware multi-touch trackpad listener
    if touchListener.start() {
        print("[+] Live hardware multi-touch trackpad listener active (MultitouchSupport).")
    } else {
        print("[i] Multi-touch trackpad unavailable or not present (running in non-gesture mode).")
    }
}

compositorLoop.physicalSizeProvider = { [weak windowManager] wid in
    windowManager?.physicalSize(for: wid)
}

if config.enableCompositor {
    if compositorLoop.start() {
        print("[+] 120Hz VBlank CompositorAnimationLoop running.")
    } else {
        print("[i] CompositorAnimationLoop running in dispatch software fallback.")
    }
}

// 7. Register for System Gestures
if connection.connectionID > 0 {
    let gestStatus = OmniBridge_RegisterForSystemGestures(connection.connectionID, 0, 0xFFFFFFFF)
    if gestStatus == .success {
        print("[+] Registered for WindowServer system gestures via SkyLight.")
    } else {
        print("[-] SkyLight system gestures registration: status \(gestStatus.rawValue) (using MultiTouch fallback).")
    }
}

// 8. Setup UI Subsystems (Hardware Borders, Desktop Shell, Status Bar)
var desktopShellManager: DesktopShellManager?
var statusBarWindow: StatusBarWindow?
var borderManager: HardwareBorderManager?

let hasInteractiveUI = config.enableDesktopShell || config.enableStatusBar || config.enableBorders

if hasInteractiveUI {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
}

if config.enableBorders && initialOmniConfig.borders.enabled {
    print("[*] Initializing Native Hardware Borders...")
    let initialFocusedColor: CGColor
    if let hex = config.borderColorHex, let customColor = CGColor.parseHex(hex) {
        initialFocusedColor = customColor
    } else if let customColor = CGColor.parseHex(initialOmniConfig.borders.color) {
        initialFocusedColor = customColor
    } else {
        initialFocusedColor = HardwareBorderView.defaultFocusedColor
    }

    let initialWidth = config.borderWidth ?? CGFloat(initialOmniConfig.borders.width)
    let initialRadius = config.borderRadius ?? CGFloat(initialOmniConfig.borders.radius)

    let bm = HardwareBorderManager(
        connectionID: connection.connectionID,
        cornerRadius: initialRadius,
        rimWidth: initialWidth,
        focusedColor: initialFocusedColor,
        followSystemAXShowBorders: config.followSystemAXBorders || initialOmniConfig.borders.followSystemAXBorders
    )
    bm.startTrackingFocus()
    bm.refreshFocusedWindowFrame()
    borderManager = bm
    print("[+] Hardware borders active: width=\(initialWidth)pt, radius=\(initialRadius)pt, mode=single active window only (zero background overhead).")
    if config.followSystemAXBorders || initialOmniConfig.borders.followSystemAXBorders {
        print("[+] Synchronizing with macOS Accessibility 'Show Borders' (AXShowBorders).")
    }
}

// 9. Wire Global Overview Hotkeys and Interactive Mouse Selection Tap
final class DaemonOverviewController: @unchecked Sendable {
    let overviewEngine: OverviewLayoutEngine
    let windowManager: LiveWindowManager?
    let borderManager: HardwareBorderManager?

    init(
        overviewEngine: OverviewLayoutEngine,
        windowManager: LiveWindowManager?,
        borderManager: HardwareBorderManager?
    ) {
        self.overviewEngine = overviewEngine
        self.windowManager = windowManager
        self.borderManager = borderManager
    }

    func syncWindows() {
        if let wm = windowManager {
            wm.syncToOverview(engine: overviewEngine)
        }
    }

    func toggle() {
        if !overviewEngine.isOverviewActive {
            syncWindows()
            overviewEngine.openOverview()
            for wid in overviewEngine.allWindowIDs() {
                if let openFrame = overviewEngine.openFrame(for: wid) {
                    windowManager?.applyPhysicalFrame(wid: wid, targetBounds: openFrame)
                }
            }
        } else {
            overviewEngine.closeOverview()
            for wid in overviewEngine.allWindowIDs() {
                if let closedFrame = overviewEngine.closedFrame(for: wid) {
                    windowManager?.applyPhysicalFrame(wid: wid, targetBounds: closedFrame)
                }
            }
        }
        Task { @MainActor [weak borderManager] in
            borderManager?.refreshFocusedWindowFrame()
        }
    }

    func dismiss() {
        overviewEngine.closeOverview()
        for wid in overviewEngine.allWindowIDs() {
            if let closedFrame = overviewEngine.closedFrame(for: wid) {
                windowManager?.applyPhysicalFrame(wid: wid, targetBounds: closedFrame)
            }
        }
        Task { @MainActor [weak borderManager] in
            borderManager?.refreshFocusedWindowFrame()
        }
    }

    func confirmSelection() {
        let selectedWID = overviewEngine.selectedWindowID
        overviewEngine.closeOverview()
        for wid in overviewEngine.allWindowIDs() {
            if let closedFrame = overviewEngine.closedFrame(for: wid) {
                windowManager?.applyPhysicalFrame(wid: wid, targetBounds: closedFrame)
            }
        }
        if let wid = selectedWID {
            windowManager?.activateSelectedWindow(wid: wid)
        }
        Task { @MainActor [weak borderManager] in
            borderManager?.refreshFocusedWindowFrame()
        }
    }

    func handleNavigation(direction: MoveDirection) {
        if let nextWID = overviewEngine.navigateSelection(direction: direction) {
            if let frame = overviewEngine.currentFrame(for: nextWID) {
                Task { @MainActor [weak borderManager] in
                    borderManager?.focusWindow(id: nextWID, cgBounds: frame, animated: true)
                }
            }
        }
    }

    func handleMouseDown(at location: CGPoint) -> Bool {
        guard overviewEngine.isOverviewActive else { return false }
        let selectedWID = overviewEngine.selectWindow(at: location)
        overviewEngine.closeOverview()
        for wid in overviewEngine.allWindowIDs() {
            if let closedFrame = overviewEngine.closedFrame(for: wid) {
                windowManager?.applyPhysicalFrame(wid: wid, targetBounds: closedFrame)
            }
        }
        if let wid = selectedWID {
            windowManager?.activateSelectedWindow(wid: wid)
        }
        Task { @MainActor [weak borderManager] in
            borderManager?.refreshFocusedWindowFrame()
        }
        return true
    }
}

let overviewController = DaemonOverviewController(
    overviewEngine: overviewEngine,
    windowManager: windowManager,
    borderManager: borderManager
)

let overviewTapCallback: CGEventTapCallBack = { proxy, type, event, refcon in
    guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
    let controller = Unmanaged<DaemonOverviewController>.fromOpaque(refcon).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = overviewTapPort {
            OmniBridge_EnableEventTap(tap, true)
        }
        return nil
    }

    if type == .leftMouseDown {
        let location = event.location
        if controller.handleMouseDown(at: location) {
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    guard type == .keyDown else { return Unmanaged.passUnretained(event) }
    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let flags = event.flags
    let isCmd = flags.contains(.maskCommand)
    let isAlt = flags.contains(.maskAlternate)

    // Global Hotkeys: cmd+alt+space (49) or cmd+alt+o (31)
    if isCmd && isAlt && (keyCode == 49 || keyCode == 31) {
        controller.toggle()
        return nil
    }

    // Active Overview Navigation & Dismissal
    if controller.overviewEngine.isOverviewActive {
        switch keyCode {
        case 53: // Escape
            controller.dismiss()
            return nil
        case 36: // Return
            controller.confirmSelection()
            return nil
        case 123: // Left
            controller.handleNavigation(direction: .left)
            return nil
        case 124: // Right
            controller.handleNavigation(direction: .right)
            return nil
        case 126: // Up
            controller.handleNavigation(direction: .up)
            return nil
        case 125: // Down
            controller.handleNavigation(direction: .down)
            return nil
        default:
            break
        }
    }

    return Unmanaged.passUnretained(event)
}

var overviewTapPort: CFMachPort?
let tapMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.leftMouseDown.rawValue)
let contextPtr = Unmanaged.passRetained(overviewController).toOpaque()
if let unmanagedTap = OmniBridge_CreateEventTap(
    .cgSessionEventTap,
    .headInsertEventTap,
    .defaultTap,
    CGEventMask(tapMask),
    overviewTapCallback,
    contextPtr
) {
    let tap = unmanagedTap.takeRetainedValue()
    OmniBridge_SetEventTapTimeout(tap, 0.0)
    OmniBridge_EnableEventTap(tap, true)
    let tapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
    CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .defaultMode)
    overviewTapPort = tap
    print("[+] Restricted SkyLight overview hotkeys (cmd+alt+space, cmd+alt+o) and mouse selection tap active.")
}

// Hook Compositor Frame Commits to Hardware Border Manager
compositorLoop.onFrameCommitted = { @Sendable frames in
    Task { @MainActor in
        guard let bm = borderManager,
              let wid = bm.currentlyFocusedWindowID,
              let cgBounds = frames[wid] else { return }
        let cocoaBounds = HardwareBorderManager.cgToCocoa(cgBounds: cgBounds)
        bm.updateWindowFrame(id: wid, frame: cocoaBounds, animated: false)
    }
}

// Hook window manager layout and focus changes
if let wm = windowManager {
    wm.onLayoutUpdated = { [weak borderManager] _ in
        Task { @MainActor in
            borderManager?.refreshFocusedWindowFrame()
        }
    }
    wm.onFocusChanged = { wid, appName, title in
        Task { @MainActor in
            if let bm = borderManager {
                if wid != 0 {
                    bm.focusWindow(id: wid)
                } else {
                    bm.unfocusActiveWindow()
                }
            }
            statusBarWindow?.updateFocusedWindow(title: title, appName: appName)
        }
    }
}

// 10. Restricted SkyLight Hotkey Engine & Runtime IPC Control Socket
var hotkeyEngine: SkyLightHotkeyEngine?
var ipcSocketServer: IPCSocketServer?

let hkEngine = SkyLightHotkeyEngine(
    windowManager: windowManager,
    config: initialOmniConfig,
    connectionID: connection.connectionID
)
hkEngine.onOverviewToggle = {
    overviewController.toggle()
}
hkEngine.onConfigReloadRequested = {
    _ = configWatcher.reloadNow()
}
if hkEngine.start() {
    print("[+] Restricted SkyLight hotkey engine active (\(hkEngine.registeredBindingCount) shortcuts registered, timeout=0.0s).")
}
hotkeyEngine = hkEngine

let socketServer = IPCSocketServer(
    windowManager: windowManager
)
socketServer.onOverviewToggle = {
    overviewController.toggle()
}
socketServer.onConfigReload = {
    _ = configWatcher.reloadNow()
}
socketServer.onBorderUpdate = { width, hex in
    Task { @MainActor in
        if let w = width {
            borderManager?.rimWidth = CGFloat(w)
        }
        if let h = hex, let color = CGColor.parseHex(h) {
            borderManager?.focusedColor = color
        }
        borderManager?.refreshFocusedWindowFrame()
    }
}
socketServer.onFullBorderUpdate = { enabled, width, hex, radius in
    Task { @MainActor in
        if let e = enabled {
            borderManager?.isEnabled = e
        }
        if let w = width {
            borderManager?.rimWidth = CGFloat(w)
        }
        if let h = hex, let color = CGColor.parseHex(h) {
            borderManager?.focusedColor = color
        }
        if let r = radius {
            borderManager?.cornerRadius = CGFloat(r)
        }
        borderManager?.refreshFocusedWindowFrame()
    }
}
socketServer.currentConfigProvider = {
    configWatcher.currentConfig
}
do {
    try socketServer.start()
    print("[+] Runtime IPC control socket active at \(socketServer.socketPath)")
} catch {
    print("[-] Failed to start IPC socket server: \(error)")
}
ipcSocketServer = socketServer

// 11. Wire Configuration Hot-Reloading
configWatcher.onConfigReloaded = { [weak windowManager, weak borderManager, weak hotkeyEngine] reloaded in
    print("[+] Configuration hot-reloaded from \(configWatcher.configURL.path)")
    hotkeyEngine?.loadBindings(from: reloaded.hotkeys)
    if let wm = windowManager {
        wm.engine.settings = reloaded.dwindle.toDwindleSettings()
        wm.filterMatrix.floatingBundleIDs = WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)
        wm.filterMatrix.blacklistedOwnerNames = WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)
        wm.refreshDisplayGeometries()
        _ = try? wm.syncWithSystem(animated: true)
    }
    Task { @MainActor in
        if let bm = borderManager {
            bm.rimWidth = reloaded.borders.width
            bm.cornerRadius = reloaded.borders.radius
            if let color = CGColor.parseHex(reloaded.borders.color) {
                bm.focusedColor = color
            }
            if !reloaded.borders.enabled {
                bm.removeAllBorders()
            } else {
                bm.refreshFocusedWindowFrame()
            }
        }
    }
}

// 12. Setup Signal Handling
@MainActor
func shutdownDaemon(sig: Int32) {
    let sigName = (sig == SIGTERM) ? "SIGTERM" : "SIGINT"
    print("\n[*] Received \(sigName). Shutting down OmniBlack cleanly...")
    if let tap = overviewTapPort {
        CGEvent.tapEnable(tap: tap, enable: false)
    }
    hotkeyEngine?.stop()
    ipcSocketServer?.stop()
    configWatcher.stop()
    eventCoordinator?.stop()
    touchListener.stop()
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

let sigSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigSource.setEventHandler { shutdownDaemon(sig: SIGINT) }
signal(SIGINT, SIG_IGN)
sigSource.resume()

let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
sigtermSource.setEventHandler { shutdownDaemon(sig: SIGTERM) }
signal(SIGTERM, SIG_IGN)
sigtermSource.resume()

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
