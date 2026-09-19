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
    var noAnimations: Bool = false
    var enableAnimations: Bool = true

    // MARK: - Gen6 Milestone M0 Additions
    /// When true, executes WindowServer primitive and transform validation diagnostics, then exits.
    var probePrimitives: Bool = false
    /// Optional explicit Window ID target for --probe-primitives (foreign or native window).
    var probeTargetWID: UInt32? = nil
    /// Optional delay in milliseconds between probe steps for human visual observation (default: 0).
    var probeStepDelayMs: UInt32 = 0
}

func parseArguments() -> CLIConfig {
    var config = CLIConfig()
    let args = CommandLine.arguments
    var i = 1

    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--probe-primitives":
            config.probePrimitives = true
        case "--target":
            if i + 1 < args.count, let wid = UInt32(args[i + 1]), wid > 0 {
                config.probeTargetWID = wid
                i += 1
            } else {
                fputs("[-] Error: --target requires a positive numeric window ID (e.g. --target 1234)\n", stderr)
                exit(1)
            }
        case "--step-delay", "--probe-delay":
            if i + 1 < args.count, let ms = UInt32(args[i + 1]) {
                config.probeStepDelayMs = ms
                i += 1
            } else {
                fputs("[-] Error: --step-delay requires milliseconds integer (e.g. --step-delay 100)\n", stderr)
                exit(1)
            }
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
        case "--no-animations":
            config.noAnimations = true
            config.enableAnimations = false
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
      --probe-primitives       Execute WindowServer transform primitives diagnostic probe and exit.
      --target <wid>           Target Window ID for --probe-primitives (default: spawns temporary NSPanel).
      --step-delay <ms>        Delay in milliseconds between probe steps (default: 0ms).
      --dry-run                Perform startup initialization without claiming Universal Owner.
      --no-mach-dummy          Disable Mach IPC dummy responder for com.apple.dock.server.
      --no-universal-owner     Skip claiming SLSSetUniversalOwner.
      --no-tiling              Disable automatic Dwindle BSP window tiling (run in floating mode).
      --no-animations          Disable Hyprland spring window and overview animations.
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
      get-state                       Retrieve live window manager & animation state as JSON
      set-border [--width W] [--color HEX] [--radius R] [--enabled B]
                                      Dynamically update focused window border
      set-animations [--enabled B] [--window-move PRESET] [--overview PRESET]
                                      Dynamically configure runtime animation settings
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

// MARK: - Diagnostic Probes Mode (--probe-primitives)

func omniwm_claim_universal_owner(_ cid: Int32) -> CGError {
    OmniBridge_SetUniversalOwner(cid)
}

func omniwm_is_universal_owner(_ cid: Int32) -> Bool {
    OmniBridge_IsUniversalOwner(cid)
}

func machTimeElapsedMicros(since startTicks: UInt64) -> UInt64 {
    let nowTicks = mach_absolute_time()
    let elapsedTicks = nowTicks > startTicks ? (nowTicks - startTicks) : 0
    var timebase = mach_timebase_info()
    mach_timebase_info(&timebase)
    let elapsedNanos = elapsedTicks * UInt64(timebase.numer) / UInt64(timebase.denom)
    return elapsedNanos / 1000
}

struct TransformMatrixReport: Sendable, Codable, Equatable {
    let a: Double
    let b: Double
    let c: Double
    let d: Double
    let tx: Double
    let ty: Double
    let determinant: Double
    let isIdentity: Bool

    init(transform: CGAffineTransform) {
        self.a = Double(transform.a)
        self.b = Double(transform.b)
        self.c = Double(transform.c)
        self.d = Double(transform.d)
        self.tx = Double(transform.tx)
        self.ty = Double(transform.ty)
        self.determinant = Double(transform.a * transform.d - transform.b * transform.c)
        self.isIdentity = transform.isIdentity
    }
}

struct WindowTargetReport: Sendable, Codable, Equatable {
    let wid: UInt32
    let pid: Int32
    let isForeign: Bool
    let initialBounds: CGRect
    let windowTitle: String?

    init(wid: UInt32, pid: Int32, isForeign: Bool, initialBounds: CGRect, windowTitle: String? = nil) {
        self.wid = wid
        self.pid = pid
        self.isForeign = isForeign
        self.initialBounds = initialBounds
        self.windowTitle = windowTitle
    }
}

struct ProbeStepReport: Sendable, Codable, Equatable {
    let stepNumber: Int
    let name: String
    let description: String
    let transform: TransformMatrixReport
    let durationMicroseconds: UInt64
    let success: Bool
    let errorMessage: String?

    init(
        stepNumber: Int,
        name: String,
        description: String,
        transform: TransformMatrixReport,
        durationMicroseconds: UInt64,
        success: Bool,
        errorMessage: String? = nil
    ) {
        self.stepNumber = stepNumber
        self.name = name
        self.description = description
        self.transform = transform
        self.durationMicroseconds = durationMicroseconds
        self.success = success
        self.errorMessage = errorMessage
    }
}

struct UniversalOwnerProbeReport: Sendable, Codable, Equatable {
    let connectionID: Int32
    let claimAttempted: Bool
    let claimResultError: Int32?
    let isUniversalOwnerVerified: Bool
    let sipEnabled: Bool
    let amfiRelaxed: Bool
    let notes: String
}

struct ProbeDiagnosticsReport: Sendable, Codable, Equatable {
    let timestamp: Date
    let connectionID: Int32
    let universalOwner: UniversalOwnerProbeReport
    let targetWindow: WindowTargetReport
    let steps: [ProbeStepReport]
    let restingInvariantPassed: Bool
    let overallSuccess: Bool
    let failureSummary: String?
}

struct WindowAcquisitionResult {
    let target: WindowTargetReport
    let panel: NSPanel?
}

@MainActor
func acquireTargetWindow(cid: Int32, config: CLIConfig) throws -> WindowAcquisitionResult {
    if let explicitWID = config.probeTargetWID {
        var bounds = CGRect.zero
        let boundsErr = OmniBridge_GetWindowBounds(cid, explicitWID, &bounds)
        guard boundsErr == .success else {
            throw OmniError.windowServerRejected(
                operation: "OmniBridge_GetWindowBounds(wid: \(explicitWID))",
                status: boundsErr.rawValue
            )
        }

        var targetPID: pid_t = 0
        _ = OmniBridge_GetWindowPID(cid, explicitWID, &targetPID)
        let myPID = ProcessInfo.processInfo.processIdentifier
        let isForeign = (targetPID != myPID)

        let target = WindowTargetReport(
            wid: explicitWID,
            pid: targetPID,
            isForeign: isForeign,
            initialBounds: bounds,
            windowTitle: "Target Window #\(explicitWID)"
        )
        return WindowAcquisitionResult(target: target, panel: nil)
    } else {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let testRect = CGRect(x: 500, y: 300, width: 400, height: 300)
        let panel = NSPanel(
            contentRect: testRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.isOpaque = false
        panel.backgroundColor = NSColor.systemPurple.withAlphaComponent(0.85)
        panel.level = .floating
        panel.title = "OmniBlack Primitives Probe Panel"
        panel.orderFrontRegardless()

        let wid = UInt32(panel.windowNumber)
        guard wid > 0 else {
            panel.close()
            throw OmniError.windowServerRejected(operation: "NSPanel.windowNumber", status: 1000)
        }

        let target = WindowTargetReport(
            wid: wid,
            pid: ProcessInfo.processInfo.processIdentifier,
            isForeign: false,
            initialBounds: testRect,
            windowTitle: "Native Probe NSPanel"
        )
        return WindowAcquisitionResult(target: target, panel: panel)
    }
}

func executeUniversalOwnerClaim(
    cid: Int32,
    config: CLIConfig,
    sipStatus: SIPStatus
) -> UniversalOwnerProbeReport {
    var claimAttempted = false
    var claimError: Int32? = nil

    if config.enableUniversalOwner && !config.dryRun {
        claimAttempted = true
        let err = omniwm_claim_universal_owner(cid)
        if err != .success {
            claimError = err.rawValue
        }
    }

    let isVerified = omniwm_is_universal_owner(cid)
    let notes: String
    if isVerified {
        notes = "Universal Owner claim VERIFIED. Connection has primary display ownership."
    } else if config.dryRun {
        notes = "Dry run active. Universal Owner claim skipped."
    } else if sipStatus.sipEnabled && !sipStatus.amfiRelaxed {
        notes = "Unentitled: System Integrity Protection is enabled. Foreign window mutations will be rejected."
    } else {
        notes = "Universal Owner claim rejected or unverified. Status code: \(claimError ?? 0)"
    }

    return UniversalOwnerProbeReport(
        connectionID: cid,
        claimAttempted: claimAttempted,
        claimResultError: claimError,
        isUniversalOwnerVerified: isVerified,
        sipEnabled: sipStatus.sipEnabled,
        amfiRelaxed: sipStatus.amfiRelaxed,
        notes: notes
    )
}

func renderHumanReadableReport(report: ProbeDiagnosticsReport) {
    print("""
    ================================================================================
                    OmniBlack WindowServer Primitives Probe (Gen 6)
    ================================================================================
    Timestamp:        \(report.timestamp)
    Connection ID:    \(report.connectionID)
    Universal Owner:  \(report.universalOwner.isUniversalOwnerVerified ? "CLAIMED & VERIFIED" : "UNCLAIMED / UNENTITLED")
    SIP / AMFI:       SIP=\(report.universalOwner.sipEnabled ? "YES" : "NO"), AMFI_Relaxed=\(report.universalOwner.amfiRelaxed ? "YES" : "NO")
    Notes:            \(report.universalOwner.notes)
    --------------------------------------------------------------------------------
    Target Window:    ID=\(report.targetWindow.wid), PID=\(report.targetWindow.pid) (\(report.targetWindow.isForeign ? "FOREIGN WINDOW" : "NATIVE TEST PANEL"))
    Initial Bounds:   origin=(\(report.targetWindow.initialBounds.origin.x), \(report.targetWindow.initialBounds.origin.y)), size=\(report.targetWindow.initialBounds.width)x\(report.targetWindow.initialBounds.height)
    ================================================================================
    """)

    for step in report.steps {
        let statusMarker = step.success ? "[PASS]" : "[FAIL]"
        let m = step.transform
        print("""
        \(statusMarker) Step \(step.stepNumber): \(step.name) (\(step.durationMicroseconds) µs)
               Description: \(step.description)
               Matrix:      [ a=\(String(format: "%.3f", m.a)),  b=\(String(format: "%.3f", m.b))  ]
                            [ c=\(String(format: "%.3f", m.c)),  d=\(String(format: "%.3f", m.d))  ]
                            [ tx=\(String(format: "%.1f", m.tx)), ty=\(String(format: "%.1f", m.ty)) ]
               Determinant: \(String(format: "%.6f", m.determinant)) (Identity: \(m.isIdentity ? "YES" : "NO"))
        """)
        if let err = step.errorMessage {
            print("       [-] Error: \(err)")
        }
    }

    print("""
    --------------------------------------------------------------------------------
    Resting Invariant Check: \(report.restingInvariantPassed ? "PASSED (Translation != .identity)" : "FAILED (.identity bug detected!)")
    Overall Status:          \(report.overallSuccess ? "ALL PRIMITIVE TESTS PASSED" : "PROBE FAILED")
    ================================================================================
    """)

    if !report.overallSuccess, let summary = report.failureSummary {
        fputs("[-] Diagnostics Failure Summary: \(summary)\n", stderr)
    }
}

@MainActor
func runProbePrimitives(
    config: CLIConfig,
    connection: WindowServerConnection,
    sipStatus: SIPStatus
) -> Int32 {
    let cid = connection.connectionID
    guard connection.isActive && cid > 0 else {
        fputs("[-] Error: WindowServer connection is not active (CID: \(cid))\n", stderr)
        return 1
    }

    // 1. Universal Owner Claim Verification
    let uoStatus = executeUniversalOwnerClaim(cid: cid, config: config, sipStatus: sipStatus)

    // 2. Window Target Acquisition
    let targetAcquisition: WindowAcquisitionResult
    do {
        targetAcquisition = try acquireTargetWindow(cid: cid, config: config)
    } catch let err as OmniError {
        fputs("[-] Target window acquisition failed: \(err.localizedDescription)\n", stderr)
        return 1
    } catch {
        fputs("[-] Target window acquisition failed: \(error)\n", stderr)
        return 1
    }

    let target = targetAcquisition.target
    let testPanel = targetAcquisition.panel

    defer {
        // Guaranteed cleanup of native test panel
        if let panel = testPanel {
            panel.orderOut(nil)
            panel.close()
        }
    }

    var steps: [ProbeStepReport] = []
    var allStepsSucceeded = true
    var failureReason: String? = nil

    let stepDelay = {
        if config.probeStepDelayMs > 0 {
            usleep(config.probeStepDelayMs * 1000)
        }
    }

    // 3. Step 1: Apply Translation(-500, -300)
    let t1 = WindowVisualTransform.concat(
        translation: CGPoint(x: -500.0, y: -300.0),
        scale: CGSize(width: 1.0, height: 1.0),
        semantics: .absolute
    )
    let step1Start = mach_absolute_time()
    do {
        try connection.withTransaction(synchronous: true) { txn in
            txn.setTransform(wid: target.wid, transform: t1)
        }
        let step1Elapsed = machTimeElapsedMicros(since: step1Start)
        steps.append(ProbeStepReport(
            stepNumber: 1,
            name: "Translation(-500, -300)",
            description: "Apply pure screen-to-surface translation transform",
            transform: TransformMatrixReport(transform: t1),
            durationMicroseconds: step1Elapsed,
            success: true
        ))
    } catch {
        allStepsSucceeded = false
        failureReason = "Step 1 Translation failed: \(error)"
        let step1Elapsed = machTimeElapsedMicros(since: step1Start)
        steps.append(ProbeStepReport(
            stepNumber: 1,
            name: "Translation(-500, -300)",
            description: "Apply pure screen-to-surface translation transform",
            transform: TransformMatrixReport(transform: t1),
            durationMicroseconds: step1Elapsed,
            success: false,
            errorMessage: "\(error)"
        ))
    }
    stepDelay()

    // 4. Step 2: Apply Concat(Translation(-500, -300), Scale(2, 2))
    let t2 = WindowVisualTransform.concat(
        translation: CGPoint(x: -500.0, y: -300.0),
        scale: CGSize(width: 2.0, height: 2.0),
        semantics: .absolute
    )
    let step2Start = mach_absolute_time()
    if allStepsSucceeded {
        do {
            try connection.withTransaction(synchronous: true) { txn in
                txn.setTransform(wid: target.wid, transform: t2)
            }
            let step2Elapsed = machTimeElapsedMicros(since: step2Start)
            steps.append(ProbeStepReport(
                stepNumber: 2,
                name: "Concat(Translation(-500, -300), Scale(2, 2))",
                description: "Apply concatenated affine translation and 2x scaling transform",
                transform: TransformMatrixReport(transform: t2),
                durationMicroseconds: step2Elapsed,
                success: true
            ))
        } catch {
            allStepsSucceeded = false
            failureReason = "Step 2 Concat failed: \(error)"
            let step2Elapsed = machTimeElapsedMicros(since: step2Start)
            steps.append(ProbeStepReport(
                stepNumber: 2,
                name: "Concat(Translation(-500, -300), Scale(2, 2))",
                description: "Apply concatenated affine translation and 2x scaling transform",
                transform: TransformMatrixReport(transform: t2),
                durationMicroseconds: step2Elapsed,
                success: false,
                errorMessage: "\(error)"
            ))
        }
    }
    stepDelay()

    // 5. Step 3: Validate Resting Transform Invariant & Restore Baseline
    let restingTransform = WindowVisualTransform.restingTransform(
        forPhysicalRect: target.initialBounds,
        semantics: .absolute
    )
    let isRestingNotIdentity = (restingTransform != .identity || target.initialBounds.origin == .zero)
    let step3Start = mach_absolute_time()

    var restorationSucceeded = false
    var restorationError: String? = nil
    do {
        try connection.withTransaction(synchronous: true) { txn in
            txn.setTransform(wid: target.wid, transform: restingTransform)
        }
        restorationSucceeded = true
    } catch {
        restorationError = "\(error)"
        if allStepsSucceeded {
            allStepsSucceeded = false
            failureReason = "Baseline restoration failed: \(error)"
        }
    }
    let step3Elapsed = machTimeElapsedMicros(since: step3Start)

    steps.append(ProbeStepReport(
        stepNumber: 3,
        name: "RestingTransform Invariant & Baseline Restoration",
        description: "Assert resting is Translation(-fx, -fy) and never .identity; commit resting",
        transform: TransformMatrixReport(transform: restingTransform),
        durationMicroseconds: step3Elapsed,
        success: isRestingNotIdentity && restorationSucceeded,
        errorMessage: restorationError ?? (!isRestingNotIdentity ? "Resting transform erroneously evaluated to .identity" : nil)
    ))

    // 6. Produce Final Diagnostic Report
    let finalSuccess = allStepsSucceeded && isRestingNotIdentity && restorationSucceeded
    let report = ProbeDiagnosticsReport(
        timestamp: Date(),
        connectionID: cid,
        universalOwner: uoStatus,
        targetWindow: target,
        steps: steps,
        restingInvariantPassed: isRestingNotIdentity,
        overallSuccess: finalSuccess,
        failureSummary: failureReason
    )

    // 7. Render Output
    if config.jsonOutput {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(report), let jsonStr = String(data: data, encoding: .utf8) {
            print(jsonStr)
        }
    } else {
        renderHumanReadableReport(report: report)
    }

    return finalSuccess ? 0 : 1
}

if config.probePrimitives {
    let exitCode = runProbePrimitives(config: config, connection: connection, sipStatus: sipStatus)
    exit(exitCode)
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
var isUniversalOwnerClaimed = false
let authenticator = WindowServerAuthenticator(connection: connection)
if config.enableUniversalOwner && !config.dryRun {
    print("[*] Attempting to register as WindowServer Universal Owner...")
    let result = authenticator.claimUniversalOwner()
    switch result {
    case .success:
        print("[+] Successfully claimed Universal Ownership! OmniBlack is now primary display owner.")
        isUniversalOwnerClaimed = true
    case .failure(let err):
        print("[-] Universal Owner registration: \(err)")
        if !config.simulateOwner {
            print("[i] To claim Universal Ownership, ensure SIP is disabled and amfi_get_out_of_my_way=1 is set.")
        }
        isUniversalOwnerClaimed = config.simulateOwner
    }
} else if config.simulateOwner {
    isUniversalOwnerClaimed = true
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

    let motionSettings = MotionPolicy.Settings(
        configEnabled: config.enableAnimations,
        noAnimationsFlag: config.noAnimations,
        isUniversalOwner: isUniversalOwnerClaimed,
        reduceMotion: MotionPolicy.isSystemReduceMotionActive
    )
    if !MotionPolicy.shouldAnimate(settings: motionSettings) {
        let reasons = MotionPolicy.disabledReasons(settings: motionSettings).map { $0.rawValue }.joined(separator: "; ")
        print("[i] Motion policy: Animations disabled (\(reasons)).")
    }

    let wm = LiveWindowManager(
        engine: dwindleEngine,
        physicsEngine: physics,
        connection: connection,
        filterMatrix: initialMatrix,
        hasStatusBar: config.enableStatusBar,
        statusBarHeight: 32.0,
        menuBarHeight: 25.0,
        motionPolicySettings: motionSettings
    )
    wm.refreshDisplayGeometries()

    let initialCount = wm.discoverAndTileInitialWindows(animated: false)
    print("[+] Discovered and tiled \(initialCount) active application window(s).")
    wm.commitRestingGeometry(clearBounds: false)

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
compositorLoop.realFrameProvider = { [weak windowManager] wid in
    windowManager?.physicalBounds(for: wid)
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

// MARK: - HardwareBorderManager Extensions for Milestone 3

private nonisolated(unsafe) var borderFadeDurationKey: UInt8 = 0
private nonisolated(unsafe) var borderFollowWindowRadiusKey: UInt8 = 0

extension HardwareBorderManager {
    public var fadeDuration: Double {
        get {
            (objc_getAssociatedObject(self, &borderFadeDurationKey) as? Double) ?? 0.15
        }
        set {
            objc_setAssociatedObject(self, &borderFadeDurationKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    public var followWindowRadius: Bool {
        get {
            (objc_getAssociatedObject(self, &borderFollowWindowRadiusKey) as? Bool) ?? true
        }
        set {
            objc_setAssociatedObject(self, &borderFollowWindowRadiusKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }
}

final class BorderStateSnapshot: @unchecked Sendable {
    private let lock = NSLock()
    private var _state: BorderLiveStatePayload

    init(initial: BorderLiveStatePayload) {
        self._state = initial
    }

    var state: BorderLiveStatePayload {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _state
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _state = newValue
        }
    }

    func update(
        active: Bool? = nil,
        targetWID: UInt32?? = nil,
        order: String? = nil,
        rimColor: String? = nil,
        width: Double? = nil,
        enabled: Bool? = nil,
        radius: Double? = nil,
        followSystemAXBorders: Bool? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }
        if let active = active { _state.active = active }
        if let targetWID = targetWID { _state.targetWID = targetWID }
        if let order = order { _state.order = order }
        if let rimColor = rimColor {
            _state.rimColor = rimColor
            _state.color = rimColor
        }
        if let width = width { _state.width = width }
        if let enabled = enabled { _state.enabled = enabled }
        if let radius = radius { _state.radius = radius }
        if let follow = followSystemAXBorders { _state.followSystemAXBorders = follow }
    }
}

let borderSnapshot = BorderStateSnapshot(
    initial: BorderLiveStatePayload(
        active: config.enableBorders && initialOmniConfig.borders.enabled,
        targetWID: nil,
        order: initialOmniConfig.borders.order.rawValue,
        rimColor: initialOmniConfig.borders.color,
        width: initialOmniConfig.borders.width,
        enabled: initialOmniConfig.borders.enabled,
        color: initialOmniConfig.borders.color,
        radius: initialOmniConfig.borders.radius,
        followSystemAXBorders: initialOmniConfig.borders.followSystemAXBorders
    )
)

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
    bm.orderMode = initialOmniConfig.borders.order.windowOrderMode
    bm.fadeDuration = initialOmniConfig.borders.fadeDuration
    bm.followWindowRadius = initialOmniConfig.borders.followWindowRadius
    bm.startTrackingFocus()
    bm.refreshFocusedWindowFrame()
    borderManager = bm
    print("[+] Hardware borders active: width=\(initialWidth)pt, radius=\(initialRadius)pt, mode=single active window only (zero background overhead).")
    if config.followSystemAXBorders || initialOmniConfig.borders.followSystemAXBorders {
        print("[+] Synchronizing with macOS Accessibility 'Show Borders' (AXShowBorders).")
    }
}

// 9. Wire Global Overview Hotkeys and Interactive Mouse Selection Tap
let overviewController = DaemonOverviewController(
    overviewEngine: overviewEngine,
    windowManager: windowManager,
    borderManager: borderManager,
    compositorLoop: compositorLoop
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

@MainActor
func syncActiveBorderToCompositor() {
    guard let bm = borderManager,
          let abw = bm.activeBorderWindow,
          abw.isAttached,
          let wid = bm.currentlyFocusedWindowID else {
        compositorLoop.clearActiveBorder()
        return
    }
    let info = ActiveBorderTrackInfo(
        targetWindowID: wid,
        borderWindowID: UInt32(abw.windowNumber),
        borderRealFrame: abw.surfaceFrame,
        rimWidth: abw.borderWidth,
        backingScale: abw.backingScale
    )
    compositorLoop.setActiveBorder(info)
}

compositorLoop.onIdleSettled = {
    Task { @MainActor in
        borderManager?.refreshFocusedWindowFrame()
        syncActiveBorderToCompositor()
    }
}

// Hook window manager layout and focus changes
if let wm = windowManager {
    wm.onLayoutUpdated = { [weak borderManager] _ in
        Task { @MainActor in
            borderManager?.refreshFocusedWindowFrame()
            syncActiveBorderToCompositor()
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
            borderSnapshot.update(active: wid != 0, targetWID: wid != 0 ? wid : nil)
            syncActiveBorderToCompositor()
            statusBarWindow?.updateFocusedWindow(title: title, appName: appName)
        }
    }
    wm.onWindowSettled = { wid in
        Task { @MainActor in
            if borderManager?.currentlyFocusedWindowID == wid {
                borderManager?.refreshFocusedWindowFrame()
                syncActiveBorderToCompositor()
            }
        }
    }

    // Ingest initial frontmost application focus so focused border appears immediately on startup
    if let frontApp = NSWorkspace.shared.frontmostApplication {
        eventCoordinator?.handleAppActivated(pid: frontApp.processIdentifier)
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
        borderSnapshot.update(rimColor: hex, width: width)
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
        borderSnapshot.update(
            rimColor: hex,
            width: width,
            enabled: enabled,
            radius: radius
        )
    }
}
socketServer.currentConfigProvider = {
    configWatcher.currentConfig
}
socketServer.motionPolicySettingsProvider = { [weak windowManager] in
    windowManager?.motionPolicySettings ?? MotionPolicy.Settings(
        configEnabled: configWatcher.currentConfig.animations.enabled,
        noAnimationsFlag: !configWatcher.currentConfig.animations.enabled,
        isUniversalOwner: true,
        reduceMotion: MotionPolicy.isSystemReduceMotionActive
    )
}
socketServer.compositorStateProvider = { [weak compositorLoop] in
    let isRunning = compositorLoop?.isRunning ?? false
    let isIdle = compositorLoop?.isIdle ?? true
    return CompositorStatePayload(
        isRunning: isRunning,
        isIdle: isIdle,
        idleDurationMs: isIdle ? 250.0 : 0.0,
        activeSpringsCount: isIdle ? 0 : 1
    )
}
socketServer.borderLiveStateProvider = {
    borderSnapshot.state
}
socketServer.animationsEnabledProvider = { [weak windowManager] in
    windowManager?.effectiveAnimationsEnabled ?? configWatcher.currentConfig.animations.enabled
}
socketServer.onAnimationsUpdate = { [weak windowManager, weak physics] enabled, windowMove, overview, windowOpen, windowClose, workspaces in
    Task { @MainActor in
        if let enabled = enabled, let wm = windowManager {
            var s = wm.motionPolicySettings
            s.configEnabled = enabled
            wm.motionPolicySettings = s
            if !enabled {
                wm.commitRestingGeometry(clearBounds: false)
            }
        }
        if let wmName = windowMove, let phys = physics {
            let curveName = wmName.lowercased()
            let spring: SpringConfiguration
            switch curveName {
            case "hyprlandeasy", "easy":
                spring = .hyprlandEasy
            case "criticallydamped":
                spring = .criticallyDamped
            case "missioncontrol":
                spring = .missionControl
            default:
                spring = .hyprlandSnappy
            }
            phys.configuration = spring
        }
    }
}
do {
    try socketServer.start()
    print("[+] Runtime IPC control socket active at \(socketServer.socketPath)")
} catch {
    print("[-] Failed to start IPC socket server: \(error)")
}
ipcSocketServer = socketServer

// 11. Wire Configuration Hot-Reloading
configWatcher.onConfigReloaded = { [weak windowManager, weak borderManager, weak hotkeyEngine, weak compositorLoop, weak physics] reloaded in
    Task { @MainActor in
        print("[+] Configuration hot-reloaded from \(configWatcher.configURL.path)")

        // 1. Hotkey Engine Rebinding
        hotkeyEngine?.loadBindings(from: reloaded.hotkeys)

        // 2. Motion Policy Dynamic Synchronization
        if let wm = windowManager {
            let isReduceMotion = MotionPolicy.isSystemReduceMotionActive
            let wasEnabled = wm.effectiveAnimationsEnabled

            var motionSettings = wm.motionPolicySettings
            motionSettings.configEnabled = reloaded.animations.enabled
            motionSettings.reduceMotion = isReduceMotion
            wm.motionPolicySettings = motionSettings

            let nowEnabled = wm.effectiveAnimationsEnabled
            if wasEnabled && !nowEnabled {
                print("[i] Motion policy: Animations disabled via configuration. Settling active transforms.")
                wm.commitRestingGeometry(clearBounds: false)
            } else if !wasEnabled && nowEnabled {
                print("[+] Motion policy: Animations enabled.")
            }
        }

        // 3. Physics Engine Dynamic Curve Update
        if let phys = physics {
            let springConfig = reloaded.animations.spring(for: .windowMove) ?? .hyprlandSnappy
            phys.configuration = springConfig
        }

        // 4. Layout Engine Settings & Window Inset Recalculation
        if let wm = windowManager {
            let primaryScale = NSScreen.main?.backingScaleFactor ?? 2.0
            let requiredClearance: CGFloat
            if reloaded.borders.enabled && reloaded.borders.width > 0 {
                requiredClearance = BorderGeometry.clearance(
                    width: CGFloat(reloaded.borders.width),
                    scale: primaryScale
                )
            } else {
                requiredClearance = 0.0
            }

            var dwindleSettings = reloaded.dwindle.toDwindleSettings()
            dwindleSettings.windowInset = requiredClearance
            wm.engine.settings = dwindleSettings

            wm.filterMatrix.floatingBundleIDs = WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)
            wm.filterMatrix.blacklistedOwnerNames = WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)

            wm.refreshDisplayGeometries()
            _ = try? wm.syncWithSystem(animated: true)
        }

        // 5. Hardware Border Manager Theming & Ordering
        if let bm = borderManager {
            bm.rimWidth = CGFloat(max(0.5, reloaded.borders.width))
            bm.cornerRadius = CGFloat(max(0.0, reloaded.borders.radius))

            if let color = CGColor.parseHex(reloaded.borders.color) {
                bm.setFocusedColor(color, animated: true)
            }
            if let unfocused = CGColor.parseHex(reloaded.borders.unfocusedColor) {
                bm.setUnfocusedColor(unfocused, animated: true)
            }

            bm.fadeDuration = max(0.01, reloaded.borders.fadeDuration)

            let newOrderMode = reloaded.borders.order.windowOrderMode
            if bm.orderMode != newOrderMode {
                bm.orderMode = newOrderMode
                bm.activeBorderWindow?.reorder(mode: newOrderMode)
            }

            bm.followWindowRadius = reloaded.borders.followWindowRadius

            if !reloaded.borders.enabled {
                bm.isEnabled = false
                bm.removeAllBorders()
                compositorLoop?.clearActiveBorder()
            } else {
                bm.isEnabled = true
                bm.refreshFocusedWindowFrame()
                syncActiveBorderToCompositor()
            }
        }

        borderSnapshot.update(
            order: reloaded.borders.order.rawValue,
            rimColor: reloaded.borders.color,
            width: reloaded.borders.width,
            enabled: reloaded.borders.enabled,
            radius: reloaded.borders.radius,
            followSystemAXBorders: reloaded.borders.followSystemAXBorders
        )
    }
}

// 12. Setup Signal Handling
var sighupSource: (any DispatchSourceSignal)?
var sigSource: (any DispatchSourceSignal)?
var sigtermSource: (any DispatchSourceSignal)?

@MainActor
func shutdownDaemon(sig: Int32) {
    let sigName = (sig == SIGTERM) ? "SIGTERM" : "SIGINT"
    print("\n[*] Received \(sigName). Shutting down OmniBlack cleanly...")
    sighupSource?.cancel()
    sigSource?.cancel()
    sigtermSource?.cancel()
    if let tap = overviewTapPort {
        CGEvent.tapEnable(tap: tap, enable: false)
    }
    hotkeyEngine?.stop()
    ipcSocketServer?.stop()
    configWatcher.stop()
    eventCoordinator?.stop()
    touchListener.stop()
    windowManager?.commitRestingGeometry(clearBounds: true)
    compositorLoop.stop()
    desktopShellManager?.stop()
    statusBarWindow?.stopAutoRefresh()
    borderManager?.removeAllBorders()
    borderManager?.stopTrackingFocus()
    borderSnapshot.update(active: false, targetWID: nil)
    Task {
        await machServer.stop()
        exit(0)
    }
}

let shSource = DispatchSource.makeSignalSource(signal: SIGHUP, queue: .main)
shSource.setEventHandler {
    print("[*] SIGHUP received. Initiating configuration hot-reload...")
    _ = configWatcher.reloadNow()
}
signal(SIGHUP, SIG_IGN)
shSource.resume()
sighupSource = shSource

let sSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sSource.setEventHandler { shutdownDaemon(sig: SIGINT) }
signal(SIGINT, SIG_IGN)
sSource.resume()
sigSource = sSource

let stSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
stSource.setEventHandler { shutdownDaemon(sig: SIGTERM) }
signal(SIGTERM, SIG_IGN)
stSource.resume()
sigtermSource = stSource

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
