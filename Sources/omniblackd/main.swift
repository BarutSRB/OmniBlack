import Foundation
import AppKit
import CoreGraphics
import OmniBridge
import OmniCore
import OmniUI

private func privateRibbonReduceMotionActive() -> Bool {
    CFPreferencesGetAppBooleanValue(
        "reduceMotion" as CFString,
        "com.apple.universalaccess" as CFString,
        nil
    )
}

/// Keeps the ribbon in sync from private WindowServer notifications. The inventory
/// scan also catches creations and removals that are not delivered to this connection.
@MainActor
private final class PrivateRibbonLifecycle {
    private let windowManager: LiveWindowManager
    private let observer: WindowServerEventObserver
    private weak var pushStream: IPCPushEventStream?
    private var inventoryTimer: DispatchSourceTimer?
    private var pendingScan: Task<Void, Never>?
    private var lastScanUptimeNs: UInt64 = 0
    private var isRunning = false
    private var didReportNotificationFailure = false

    init(windowManager: LiveWindowManager, observer: WindowServerEventObserver, pushStream: IPCPushEventStream?) {
        self.windowManager = windowManager
        self.observer = observer
        self.pushStream = pushStream
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        observer.onEventsDispatched = { [weak self] events in
            Task { @MainActor [weak self] in
                self?.receive(events)
            }
        }

        if observer.start() {
            print("[+] Private SkyLight ribbon window notifications active.")
            refreshTrackedNotifications()
        } else {
            print("[i] SkyLight ribbon notifications unavailable; private inventory timer remains active.")
        }

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + .seconds(2), repeating: .seconds(2), leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.scanInventory()
            }
        }
        timer.resume()
        inventoryTimer = timer
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        pendingScan?.cancel()
        pendingScan = nil
        inventoryTimer?.cancel()
        inventoryTimer = nil
        observer.stop()
    }

    private func receive(_ events: [WindowServerEvent]) {
        guard isRunning else { return }
        for event in events {
            switch event {
            case .moved(let wid, let frame), .resized(let wid, let frame):
                if frame != .zero {
                    pushStream?.emitWindowGeometry(windowID: wid, bounds: frame, isAnimating: false)
                }
            case .focusOrSpaceChanged(let wid):
                if wid > 0 {
                    pushStream?.emitWindowFocused(windowID: wid, prevWindowID: nil)
                }
            default:
                break
            }
        }

        // The last focus notification in a burst wins. Programmatic focus is
        // already handled by LiveWindowManager and must not start another spring.
        if let wid = events.compactMap({ event -> UInt32? in
            if case .focusOrSpaceChanged(let wid) = event { return wid }
            return nil
        }).last, wid > 0,
           windowManager.isTracked(windowID: wid),
           windowManager.currentFocusedWindowID != wid {
            windowManager.handleExternalWindowFocused(wid: wid)
        }

        scheduleInventoryScan()
    }

    private func scheduleInventoryScan() {
        guard pendingScan == nil else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        let elapsed = now >= lastScanUptimeNs ? now - lastScanUptimeNs : 0
        let minimumInterval: UInt64 = 500_000_000
        let delay = max(120_000_000, elapsed < minimumInterval ? minimumInterval - elapsed : 0)
        pendingScan = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled, let self else { return }
            self.pendingScan = nil
            self.scanInventory()
        }
    }

    private func scanInventory() {
        guard isRunning else { return }
        lastScanUptimeNs = DispatchTime.now().uptimeNanoseconds
        let discovered = windowManager.discoverWindows()
        let needsSync = discovered.count != windowManager.managedWindowCount || discovered.contains { candidate in
            guard let tracked = windowManager.managedWindow(for: candidate.id) else { return true }
            if tracked.info.owningPID != candidate.info.owningPID ||
                tracked.displayID != candidate.displayID || tracked.workspaceID != candidate.workspaceID ||
                tracked.decision.isTiled != candidate.decision.isTiled {
                return true
            }
            let physical = windowManager.physicalSize(for: candidate.id) ?? tracked.info.bounds.size
            return abs(physical.width - candidate.info.bounds.width) > 0.5 ||
                abs(physical.height - candidate.info.bounds.height) > 0.5
        }

        if needsSync {
            do {
                _ = try windowManager.syncWithSystem(animated: true)
                let focused = windowManager.currentFocusedWindowID
                if (focused.map { !windowManager.isTracked(windowID: $0) } ?? true),
                   let replacement = discovered.first(where: { $0.decision.isTiled }) {
                    windowManager.handleExternalWindowFocused(wid: replacement.id)
                }
            } catch {
                print("[-] Private ribbon inventory reconciliation failed: \(error)")
            }
        }
        refreshTrackedNotifications()
    }

    private func refreshTrackedNotifications() {
        let ids = windowManager.getAllManagedWindows().map(\.id)
        guard observer.updateTrackedWindows(ids) else {
            if !didReportNotificationFailure {
                print("[i] SkyLight per-window notification request failed; private inventory timer remains active.")
                didReportNotificationFailure = true
            }
            return
        }
        didReportNotificationFailure = false
    }
}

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
    var jsonOutput: Bool = false
    var testOverview: String? = nil // "open", "close", "toggle"
    var borderColorHex: String? = nil
    var borderWidth: CGFloat? = nil
    var borderRadius: CGFloat? = nil
    var followSystemAXBorders: Bool = false
    var runWatchdog: Bool = false
    var restoreDockImmediately: Bool = false
    var enableTiling: Bool = true
    var startInRibbon: Bool = false
    var noAnimations: Bool = false
    var enableAnimations: Bool = true

    // MARK: - Gen6 Milestone M0 Additions
    /// When true, executes WindowServer primitive and transform validation diagnostics, then exits.
    var probePrimitives: Bool = false
    /// Optional explicit Window ID target for --probe-primitives (foreign or native window).
    var probeTargetWID: UInt32? = nil
    /// Optional delay in milliseconds between probe steps for human visual observation (default: 0).
    var probeStepDelayMs: UInt32 = 0

    /// Direct window resize targets
    var resizeTargetWID: UInt32? = nil
    var resizeTargetWidth: Double? = nil
    var resizeTargetHeight: Double? = nil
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
        case "--resize-window":
            if i + 3 < args.count,
               let wid = UInt32(args[i + 1]),
               let w = Double(args[i + 2]),
               let h = Double(args[i + 3]) {
                config.resizeTargetWID = wid
                config.resizeTargetWidth = w
                config.resizeTargetHeight = h
                i += 3
            } else {
                fputs("[-] Error: --resize-window requires <wid> <width> <height> (e.g. --resize-window 906 80 80)\n", stderr)
                exit(1)
            }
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
        case "--ribbon":
            config.startInRibbon = true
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
        case "--json":
            config.jsonOutput = true
        case "--overview-toggle":
            config.testOverview = "toggle"
        case "--overview-open":
            config.testOverview = "open"
        case "--overview-close":
            config.testOverview = "close"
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
      --ribbon                 Start directly in Niri ribbon layout.
      --no-animations          Disable Hyprland spring window and overview animations.
      --no-compositor          Disable 120Hz VBlank compositor animation loop.
      --desktop-shell          Spawn native dark desktop wallpaper window at kCGDesktopWindowLevel.
      --status-bar             Launch minimalist status bar at kCGStatusWindowLevel.
      --no-borders             Disable native CALayer.rimColor hardware borders.
      --border-color <hex>     Set focused border color in hex (default: #33D17A emerald).
      --border-width <pt>      Set border rim width in points (default: 2.5).
      --border-radius <pt>     Set border corner radius in points (default: 10.0).
      --border-follow-system-ax Synchronize with macOS Accessibility 'Show Borders' (AXShowBorders).
      --overview-toggle        Demonstrate Mission Control overview toggle animation and exit.
      --overview-open          Demonstrate Mission Control overview open animation and exit.
      --overview-close         Demonstrate Mission Control overview close animation and exit.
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
      listen                          Stream real-time compositor events (newline-delimited JSON)

      togglespecialworkspace [name]   Toggle visibility of named special scratchpad workspace
      movetoworkspace <ws> [id]       Move window to workspace (e.g. special:scratch or 2)
      splitratio <float>              Adjust split ratio of focused dwindle container (e.g. +0.1, -0.1)
      windowrulev2 "<rule string>"    Add dynamic window rule v2
      focus-col <left|right>          Focus adjacent column in ribbon mode
      consume-col [left|right]        Consume adjacent window into active column
      expel-col [left|right]          Expel active window into new adjacent column
      set-column-width <1/3|1/2|2/3|1/1>
                                      Set active column width preset in ribbon mode
      set-layout <dwindle|ribbon>     Switch active layout engine
      swapsplit [id]                  Swap first and second children in dwindle split container
      rotatesplit [cw|ccw] [id]       Rotate dwindle split container orientation (90° CW or CCW)
      movetoroot [id]                 Promote window to primary branch at root of dwindle tree
      preselect <left|right|up|down|clear> [id]
                                      Preselect split direction or clear preselection
      clear-preselect [id]            Clear active split direction preselection
      swap-window-in-place <left|right> [id]
                                      Swap window with active tile in adjacent column in-place
      maximize-col                    Toggle active column between saved width and full viewport
      expand-col                      Expand active column to fill remaining available viewport width
      center-col                      Re-center camera projection to active column
      center-visible-cols             Center visible column bounding cluster within viewport
      set-window-height <delta> [id]  Adjust fixed height constraint on window by delta
      reset-window-height [id]        Reset window height to auto-proportional sizing

    Options:
      -s, --socket <path>             Custom socket path (default: ~/.config/omniblack/omniblack.sock)
      -t, --timeout <seconds>         Connection & read timeout in seconds (default: 2.0)
      -j, --json                      Output response formatted as JSON
      -h, --help                      Show this help message and exit
    """)
}

func resolveSocketPath(explicitPath: String?) -> String {
    // Tier 1: Explicit CLI option (-s / --socket)
    if let explicit = explicitPath, !explicit.isEmpty {
        return explicit
    }
    // Tier 2: Environment variable OMNIBLACK_SOCKET
    if let env = ProcessInfo.processInfo.environment["OMNIBLACK_SOCKET"], !env.isEmpty {
        return env
    }
    // Tier 3: Default temporary socket (/tmp/omniblack.sock)
    let tmpPath = "/tmp/omniblack.sock"
    if FileManager.default.fileExists(atPath: tmpPath) {
        return tmpPath
    }
    // Tier 4: User config socket (~/.config/omniblack/omniblack.sock)
    let defaultPath = IPCSocketServer.defaultSocketPath
    if FileManager.default.fileExists(atPath: defaultPath) {
        return defaultPath
    }
    return defaultPath
}

func handleIPCClientCommand(arguments: [String]) {
    let rawArgs = (arguments.first == "msg") ? Array(arguments.dropFirst()) : arguments

    if rawArgs.isEmpty || rawArgs.contains("-h") || rawArgs.contains("--help") || rawArgs.first == "help" {
        printIPCClientUsage()
        exit(0)
    }

    var explicitSocketPath: String? = nil
    var timeoutSeconds: Double = 2.0
    var forceJSON = false
    var commandTokens: [String] = []

    var idx = 0
    while idx < rawArgs.count {
        let arg = rawArgs[idx]
        switch arg {
        case "-s", "--socket":
            if idx + 1 < rawArgs.count {
                explicitSocketPath = rawArgs[idx + 1]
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

    let socketPath = resolveSocketPath(explicitPath: explicitSocketPath)
    let primary = commandTokens[0].lowercased()
    let subArgs = Array(commandTokens.dropFirst())

    if primary == "listen" || primary == "events" {
        let eventsSocketPath = explicitSocketPath ?? IPCPushEventStream.defaultSocketPath
        do {
            try IPCPushEventClient.listen(socketPath: eventsSocketPath) { line in
                print(line)
                fflush(stdout)
                return true
            }
            exit(0)
        } catch let err as POSIXError {
            switch err.code {
            case .ENOENT:
                fputs("[-] Error: omniblack events socket not found at \(eventsSocketPath)\n", stderr)
                fputs("[i] Ensure omniblackd daemon is running. Start with: omniblackd\n", stderr)
            case .ECONNREFUSED:
                fputs("[-] Error: Connection refused at \(eventsSocketPath)\n", stderr)
                fputs("[i] omniblackd daemon may have stopped or events socket is stale.\n", stderr)
            default:
                fputs("[-] Error connecting to event stream: \(err.localizedDescription)\n", stderr)
            }
            exit(1)
        } catch {
            fputs("[-] Error connecting to event stream: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    let commandPayload: String
    switch primary {
    case "togglespecialworkspace", "toggle-special-workspace":
        let name = subArgs.first ?? "special"
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "toggle_special_workspace",
            "params": ["name": name]
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "togglespecialworkspace \(name)"
        }

    case "movetoworkspace", "move-to-workspace":
        guard let targetWS = subArgs.first, !targetWS.isEmpty else {
            fputs("[-] Error: movetoworkspace requires target workspace (e.g. movetoworkspace 2 or movetoworkspace special:scratch)\n", stderr)
            exit(1)
        }
        var params: [String: Any] = ["workspace": targetWS]
        if subArgs.count > 1, let wid = UInt32(subArgs[1]) {
            params["window_id"] = wid
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "move_to_workspace",
            "params": params
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = commandTokens.joined(separator: " ")
        }

    case "splitratio", "split-ratio":
        guard let floatStr = subArgs.first, let val = Double(floatStr) else {
            fputs("[-] Error: splitratio requires numeric float delta (e.g. splitratio 0.05 or splitratio -0.1)\n", stderr)
            exit(1)
        }
        var params: [String: Any] = [:]
        if floatStr.hasPrefix("+") || floatStr.hasPrefix("-") {
            params["delta"] = val
        } else if subArgs.first?.lowercased() == "exact" && subArgs.count > 1, let exactVal = Double(subArgs[1]) {
            params["ratio"] = exactVal
        } else {
            params["delta"] = val
        }
        if subArgs.count > 1, let wid = UInt32(subArgs.last!) {
            params["window_id"] = wid
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "split_ratio",
            "params": params
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = commandTokens.joined(separator: " ")
        }

    case "windowrulev2", "windowrule-v2", "windowrule_v2":
        guard !subArgs.isEmpty else {
            fputs("[-] Error: windowrulev2 requires rule string\n", stderr)
            exit(1)
        }
        var ruleStr = subArgs.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if (ruleStr.hasPrefix("\"") && ruleStr.hasSuffix("\"")) ||
           (ruleStr.hasPrefix("'") && ruleStr.hasSuffix("'")) {
            ruleStr = String(ruleStr.dropFirst().dropLast())
        }
        guard !ruleStr.isEmpty else {
            fputs("[-] Error: windowrulev2 requires rule string\n", stderr)
            exit(1)
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "add_rule",
            "params": ["rule": ruleStr]
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "add_rule \(ruleStr)"
        }

    case "focus-col", "focus_col", "focus-column", "focus_column":
        guard let dir = subArgs.first?.lowercased(), dir == "left" || dir == "right" else {
            fputs("[-] Error: focus-col requires direction 'left' or 'right'\n", stderr)
            exit(1)
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "focus_column",
            "params": ["direction": dir]
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "focus_column \(dir)"
        }

    case "consume-col", "consume_col", "consume-window", "consume_window":
        let dir = subArgs.first?.lowercased() ?? "right"
        guard dir == "left" || dir == "right" else {
            fputs("[-] Error: consume-col direction must be 'left' or 'right'\n", stderr)
            exit(1)
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "consume_window",
            "params": ["direction": dir]
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "consume_window \(dir)"
        }

    case "expel-col", "expel_col", "expel-window", "expel_window":
        let dir = subArgs.first?.lowercased() ?? "right"
        guard dir == "left" || dir == "right" else {
            fputs("[-] Error: expel-col direction must be 'left' or 'right'\n", stderr)
            exit(1)
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "expel_window",
            "params": ["direction": dir]
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "expel_window \(dir)"
        }

    case "set-column-width", "set_column_width":
        guard let widthStr = subArgs.first, !widthStr.isEmpty else {
            fputs("[-] Error: set-column-width requires valid preset: 1/3, 1/2, 2/3, 1/1 (or numeric proportion)\n", stderr)
            exit(1)
        }
        let validPresets = ["1/3", "1/2", "2/3", "1/1", "full", "half"]
        if !validPresets.contains(widthStr.lowercased()) && Double(widthStr) == nil {
            fputs("[-] Error: set-column-width requires valid preset: 1/3, 1/2, 2/3, 1/1 (or numeric proportion)\n", stderr)
            exit(1)
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "set_column_width",
            "params": ["width": widthStr]
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "set_column_width \(widthStr)"
        }

    case "set-layout", "set_layout":
        guard let layoutStr = subArgs.first?.lowercased(), layoutStr == "dwindle" || layoutStr == "ribbon" else {
            fputs("[-] Error: set-layout requires layout type 'dwindle' or 'ribbon'\n", stderr)
            exit(1)
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "set_layout",
            "params": ["layout": layoutStr]
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "set_layout \(layoutStr)"
        }

    case "swapsplit", "swap-split", "swap_split":
        var params: [String: Any] = [:]
        if let first = subArgs.first, let num = UInt32(first) {
            params["targetID"] = num
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "swapsplit",
            "params": params
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "swapsplit"
        }

    case "rotatesplit", "rotate-split", "rotate_split":
        var params: [String: Any] = ["clockwise": true]
        for arg in subArgs {
            let lower = arg.lowercased()
            if lower == "ccw" || lower == "counter-clockwise" || lower == "counterclockwise" || lower == "--ccw" {
                params["clockwise"] = false
            } else if lower == "cw" || lower == "clockwise" || lower == "--cw" {
                params["clockwise"] = true
            } else if let num = UInt32(arg) {
                params["targetID"] = num
            }
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "rotatesplit",
            "params": params
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "rotatesplit"
        }

    case "movetoroot", "move-to-root", "move_to_root":
        var params: [String: Any] = [:]
        if let first = subArgs.first, let num = UInt32(first) {
            params["targetID"] = num
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "movetoroot",
            "params": params
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "movetoroot"
        }

    case "preselect":
        guard let dirStr = subArgs.first?.lowercased() else {
            fputs("[-] Error: preselect requires direction: left, right, up, down, or clear\n", stderr)
            exit(1)
        }
        if dirStr == "clear" || dirStr == "cancel" || dirStr == "reset" {
            var params: [String: Any] = [:]
            if subArgs.count > 1, let num = UInt32(subArgs[1]) {
                params["targetID"] = num
            }
            let reqDict: [String: Any] = [
                "jsonrpc": "2.0",
                "id": 1,
                "method": "clear_preselect",
                "params": params
            ]
            if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
                commandPayload = s
            } else {
                commandPayload = "clear_preselect"
            }
        } else {
            guard ["left", "right", "up", "down", "h", "l", "k", "j"].contains(dirStr) else {
                fputs("[-] Error: preselect requires direction: left, right, up, down, or clear\n", stderr)
                exit(1)
            }
            var params: [String: Any] = ["direction": dirStr]
            if subArgs.count > 1, let num = UInt32(subArgs[1]) {
                params["targetID"] = num
            }
            let reqDict: [String: Any] = [
                "jsonrpc": "2.0",
                "id": 1,
                "method": "preselect",
                "params": params
            ]
            if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
                commandPayload = s
            } else {
                commandPayload = "preselect \(dirStr)"
            }
        }

    case "clear-preselect", "clear_preselect", "clearpreselect":
        var params: [String: Any] = [:]
        if let first = subArgs.first, let num = UInt32(first) {
            params["targetID"] = num
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "clear_preselect",
            "params": params
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "clear_preselect"
        }

    case "swap-window-in-place", "swap_window_in_place", "swap-in-place", "swap_in_place":
        guard let dirStr = subArgs.first?.lowercased(), dirStr == "left" || dirStr == "right" else {
            fputs("[-] Error: swap-window-in-place direction must be 'left' or 'right'\n", stderr)
            exit(1)
        }
        var params: [String: Any] = ["direction": dirStr]
        if subArgs.count > 1, let num = UInt32(subArgs[1]) {
            params["targetID"] = num
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "swap_window_in_place",
            "params": params
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "swap_window_in_place \(dirStr)"
        }

    case "maximize-col", "maximize_col", "maximize-column", "maximize_column":
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "maximize_column",
            "params": [:]
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "maximize_column"
        }

    case "expand-col", "expand_col", "expand-column", "expand_column":
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "expand_column",
            "params": [:]
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "expand_column"
        }

    case "center-col", "center_col", "center-column", "center_column":
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "center_column",
            "params": [:]
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "center_column"
        }

    case "center-visible-cols", "center_visible_cols", "center-visible-columns", "center_visible_columns":
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "center_visible_columns",
            "params": [:]
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "center_visible_columns"
        }

    case "set-window-height", "set_window_height":
        guard let deltaStr = subArgs.first, let d = Double(deltaStr) else {
            fputs("[-] Error: set-window-height requires numeric delta (e.g. +50 or -50)\n", stderr)
            exit(1)
        }
        var params: [String: Any] = ["delta": d]
        if subArgs.count > 1, let num = UInt32(subArgs[1]) {
            params["targetID"] = num
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "set_window_height",
            "params": params
        ]
        if let data = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: data, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "set_window_height \(d)"
        }

    case "reset-window-height", "reset_window_height":
        var params: [String: Any] = [:]
        if let first = subArgs.first, let num = UInt32(first) {
            params["targetID"] = num
        }
        let reqDict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "reset_window_height",
            "params": params
        ]
        if let d = try? JSONSerialization.data(withJSONObject: reqDict), let s = String(data: d, encoding: .utf8) {
            commandPayload = s
        } else {
            commandPayload = "reset_window_height"
        }

    default:
        commandPayload = commandTokens.joined(separator: " ")
    }

    do {
        let response = try IPCSocketClient.send(command: commandPayload, socketPath: socketPath, timeoutSeconds: timeoutSeconds)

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
            if forceJSON || primaryCommand == "get_state" || primaryCommand == "status" || primaryCommand == "get_rules" || primaryCommand == "rules" {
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

if CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "msg" {
    handleIPCClientCommand(arguments: Array(CommandLine.arguments.dropFirst(2)))
}

// MARK: - Main Execution

let config = parseArguments()
let privateRibbonMode = config.startInRibbon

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

func runResizeWindow(
    wid: UInt32,
    width: Double,
    height: Double,
    connection: WindowServerConnection
) -> Int32 {
    let cid = connection.connectionID
    guard connection.isActive && cid > 0 else {
        fputs("[-] Error: WindowServer connection is not active (CID: \(cid))\n", stderr)
        return 1
    }

    var ownerPID: Int32 = 0
    let errOwner = OmniBridge_GetWindowOwner(cid, wid, &ownerPID)
    var currentBounds = CGRect.zero
    _ = OmniBridge_GetWindowBounds(cid, wid, &currentBounds)

    print("================================================================================")
    print("                    OmniBlack Direct Window Resizer                             ")
    print("================================================================================")
    print("Target Window ID: \(wid)")
    print("Owner PID:        \(ownerPID) (status: \(errOwner))")
    print("Current Bounds:   origin=(\(currentBounds.origin.x), \(currentBounds.origin.y)), size=\(currentBounds.width)x\(currentBounds.height)")
    print("Target Size:      \(width)x\(height)")
    print("--------------------------------------------------------------------------------")

    let targetBounds = CGRect(
        x: currentBounds.origin.x,
        y: currentBounds.origin.y,
        width: CGFloat(width),
        height: CGFloat(height)
    )

    // 1. Dispatch native client view reflow via Mach MIG Routine 860005 (zero public AX)
    if ownerPID > 0 {
        print("[*] Dispatching native Mach MIG layout reflow request to PID \(ownerPID)...")
        let res = resizeClientWindowDirect(
            port: 0,
            pid: ownerPID,
            windowID: wid,
            width: width,
            height: height,
            timeoutMs: 250
        )
        print("[+] Mach MIG client reflow result: \(res)")
    }

    // 2. Commit atomic WindowServer display transaction
    print("[*] Committing atomic WindowServer display transaction...")
    do {
        try connection.withTransaction(synchronous: true) { txn in
            txn.setLockedBounds(wid: wid, bounds: targetBounds)
            if CGFloat(width) < currentBounds.width || CGFloat(height) < currentBounds.height {
                let tx = WindowVisualTransform.screenTransform(
                    forPresentedRect: targetBounds,
                    physicalRect: currentBounds,
                    physicalSize: currentBounds.size,
                    semantics: .absolute
                )
                txn.setTransform(wid: wid, transform: tx)
            } else {
                txn.setTransform(wid: wid, transform: .identity)
            }
        }
        print("[+] SUCCESS: Window \(wid) successfully resized to \(width)x\(height) in WindowServer!")
        print("================================================================================")
        return 0
    } catch {
        fputs("[-] Transaction failed: \(error)\n", stderr)
        return 1
    }
}

if let wid = config.resizeTargetWID, let w = config.resizeTargetWidth, let h = config.resizeTargetHeight {
    let exitCode = runResizeWindow(wid: wid, width: w, height: h, connection: connection)
    exit(exitCode)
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
        print("[i] To claim Universal Ownership, ensure SIP is disabled and amfi_get_out_of_my_way=1 is set.")
        isUniversalOwnerClaimed = false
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
    print("[*] Initializing \(config.startInRibbon ? "Niri ribbon" : "Dwindle BSP") Layout Engine & Live Window Manager...")
    let dwindleEngine = DwindleLayoutEngine(settings: initialOmniConfig.dwindle.toDwindleSettings())
    var initialMatrix = WindowFilterMatrix()
    initialMatrix.floatingBundleIDs.formUnion(initialOmniConfig.rules.float)
    initialMatrix.blacklistedOwnerNames.formUnion(initialOmniConfig.rules.ignore)

    let motionSettings = MotionPolicy.Settings(
        configEnabled: config.enableAnimations,
        noAnimationsFlag: config.noAnimations,
        isUniversalOwner: isUniversalOwnerClaimed,
        reduceMotion: privateRibbonMode ? privateRibbonReduceMotionActive() : MotionPolicy.isSystemReduceMotionActive
    )
    if !MotionPolicy.shouldAnimate(settings: motionSettings) {
        let reasons = MotionPolicy.disabledReasons(settings: motionSettings).map { $0.rawValue }.joined(separator: "; ")
        print("[i] Motion policy: Animations disabled (\(reasons)).")
    }

    let wm = LiveWindowManager(
        engine: dwindleEngine,
        niriEngine: NiriLayoutEngine(settings: initialOmniConfig.niri.toNiriSettings()),
        activeLayoutType: config.startInRibbon ? .ribbon : .dwindle,
        preserveNativeWindowSizeInRibbon: true,
        physicsEngine: physics,
        connection: connection,
        filterMatrix: initialMatrix,
        hasStatusBar: config.enableStatusBar,
        statusBarHeight: 32.0,
        menuBarHeight: 25.0,
        motionPolicySettings: motionSettings,
        defaultAnimationStyle: config.startInRibbon ? .slide(direction: .right) : .popin(minPercent: 0.87)
    )
    wm.refreshDisplayGeometries()

    let initialCount = wm.discoverAndTileInitialWindows(animated: false)
    print("[+] Discovered and tiled \(initialCount) active application window(s).")
    wm.commitRestingGeometry(clearBounds: false)

    windowManager = wm
    if !config.startInRibbon {
        let ec = LiveEventCoordinator(windowManager: wm)
        ec.start()
        eventCoordinator = ec
        print("[+] Live window lifecycle event listeners active (NSWorkspace & AXObserver).")
    }
}

// 4. Initialize Overview, Workspace, Ribbon, and Gesture Engines
let overviewEngine = OverviewLayoutEngine()
let workspaceCoordinator = WorkspaceSwipeCoordinator()
let ribbonCoordinator = RibbonSwipeCoordinator()
let gestureEngine = MultiTouchGestureEngine(
    overviewEngine: overviewEngine,
    workspaceCoordinator: workspaceCoordinator,
    ribbonCoordinator: ribbonCoordinator,
    isRibbonModeEnabled: (windowManager?.activeLayoutType == .ribbon)
)
let compositorLoop = CompositorAnimationLoop(
    connectionID: connection.connectionID,
    physicsEngine: physics,
    overviewEngine: overviewEngine,
    workspaceCoordinator: workspaceCoordinator,
    ribbonCoordinator: ribbonCoordinator
)
let touchListener = HardwareTouchListener(gestureEngine: gestureEngine)

gestureEngine.ribbonDataProvider = { [weak windowManager] in
    guard let wm = windowManager else { return nil }
    let ws = wm.activeWorkspace(for: 0)
    return wm.niriEngine.ribbonSwipeData(for: ws, displayID: 0)
}

gestureEngine.onOverviewProgressChanged = { [weak compositorLoop] _ in
    compositorLoop?.requestAnimation()
}
gestureEngine.onWorkspaceOffsetChanged = { [weak compositorLoop] _, _ in
    compositorLoop?.requestAnimation()
}
gestureEngine.onRibbonOffsetChanged = { [weak compositorLoop] _, _ in
    compositorLoop?.requestAnimation()
}

ribbonCoordinator.onSettled = { [weak windowManager, weak ribbonCoordinator] settledColumn in
    Task { @MainActor in
        guard let wm = windowManager else { return }
        let ws = wm.activeWorkspace(for: 0)
        wm.niriEngine.focusColumn(index: settledColumn, in: ws)
        _ = try? wm.syncWithSystem(animated: false)
        ribbonCoordinator?.resetOffset(0.0)
    }
}

workspaceCoordinator.onSettled = { [weak windowManager] destWS in
    Task { @MainActor in
        guard let wm = windowManager else { return }
        wm.switchToWorkspace(destWS, animated: false)
    }
}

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

// 6. Handle Multi-Touch Hardware Ingestion
if touchListener.start() {
    print("[+] Live hardware multi-touch trackpad listener active (MultitouchSupport).")
} else {
    print("[i] Multi-touch trackpad unavailable or not present (running in non-gesture mode).")
}

compositorLoop.physicalSizeProvider = { [weak windowManager] wid in
    windowManager?.physicalSize(for: wid)
}
compositorLoop.realFrameProvider = { [weak windowManager] wid in
    windowManager?.physicalBounds(for: wid)
}
compositorLoop.activeWindowsProvider = { [weak windowManager] in
    windowManager?.activeTiledWindowFrames() ?? [:]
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
        borderRealFrame: abw.surfaceFrameCG,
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

    // The SkyLight window query is ordered front to back; select its first tiled
    // window without asking public application or Accessibility services.
    if config.startInRibbon {
        if let frontWindow = wm.discoverWindows().first(where: { $0.decision.isTiled }) {
            wm.handleExternalWindowFocused(wid: frontWindow.id)
        }
    } else if let frontApp = NSWorkspace.shared.frontmostApplication {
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
        reduceMotion: privateRibbonMode ? privateRibbonReduceMotionActive() : MotionPolicy.isSystemReduceMotionActive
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

// 10b. Push Event Stream & Native Compositor Disarm (Milestone Gen 15 M1)
var pushEventStream: IPCPushEventStream?
var wsEventObserver: WindowServerEventObserver?
private var privateRibbonLifecycle: PrivateRibbonLifecycle?

// Disarm conflicting native symbolic hotkeys (32, 33, 34, 79, 80, 81-85)
let disarmedHotkeys = SymbolicHotkeyDisarmManager.shared.disarmConflictingHotkeys()
if !disarmedHotkeys.isEmpty {
    print("[+] Disarmed \(disarmedHotkeys.count) conflicting native Mission Control / Spaces hotkeys (\(disarmedHotkeys.map(String.init).joined(separator: ", "))).")
}

// Disarm native macOS 15+ edge-drag tiling
if NativeTilingDisarmManager.shared.disarm() {
    print("[+] Disarmed native macOS 15+ edge-drag tiling and margins.")
}

// Fail-safe deterministic restoration on unhandled exit
atexit {
    _ = SymbolicHotkeyDisarmManager.shared.restoreAll()
    _ = NativeTilingDisarmManager.shared.restore()
}

// Initialize and start IPC push event stream
let pes = IPCPushEventStream()
pes.snapshotProvider = { [weak windowManager] in
    windowManager?.captureCompositorSnapshot()
}
do {
    try pes.start()
    print("[+] IPC push event stream listening on \(pes.socketPath)")
    pushEventStream = pes
    windowManager?.pushEventStream = pes
} catch {
    print("[-] Failed to start IPC push event stream: \(error)")
}

if connection.connectionID > 0 {
    let observer = WindowServerEventObserver(connectionID: connection.connectionID)
    if config.startInRibbon, let wm = windowManager {
        let lifecycle = PrivateRibbonLifecycle(windowManager: wm, observer: observer, pushStream: pes)
        lifecycle.start()
        privateRibbonLifecycle = lifecycle
    } else {
        observer.onEventsDispatched = { [weak pes] events in
            for ev in events {
                switch ev {
                case .moved(let wid, let frame):
                    if frame != .zero {
                        pes?.emitWindowGeometry(windowID: wid, bounds: frame, isAnimating: false)
                    }
                case .resized(let wid, let frame):
                    if frame != .zero {
                        pes?.emitWindowGeometry(windowID: wid, bounds: frame, isAnimating: false)
                    }
                case .focusOrSpaceChanged(let wid):
                    if wid > 0 {
                        pes?.emitWindowFocused(windowID: wid, prevWindowID: nil)
                    }
                default:
                    break
                }
            }
        }
        if !observer.start() {
            print("[i] SkyLight window notifications unavailable.")
        }
    }
    wsEventObserver = observer
}

configWatcher.onConfigError = { [weak pes] errorMsg in
    pes?.emitConfigError(message: errorMsg)
}

// 11. Wire Configuration Hot-Reloading
configWatcher.onConfigReloaded = { [weak windowManager, weak borderManager, weak hotkeyEngine, weak compositorLoop, weak physics, weak gestureEngine] reloaded in
    Task { @MainActor in
        print("[+] Configuration hot-reloaded from \(configWatcher.configURL.path)")

        // 1. Hotkey Engine Rebinding
        hotkeyEngine?.loadBindings(from: reloaded.hotkeys)

        // 2. Motion Policy Dynamic Synchronization
        if let wm = windowManager {
            let isReduceMotion = privateRibbonMode ? privateRibbonReduceMotionActive() : MotionPolicy.isSystemReduceMotionActive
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
            let primaryScale = privateRibbonMode ? 2.0 : (NSScreen.main?.backingScaleFactor ?? 2.0)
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

            wm.applyConfig(reloaded)
            gestureEngine?.isRibbonModeEnabled = (wm.activeLayoutType == .ribbon)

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
        OmniBridge_EnableEventTap(tap, false)
    }
    hotkeyEngine?.stop()
    ipcSocketServer?.stop()
    configWatcher.stop()
    eventCoordinator?.stop()
    privateRibbonLifecycle?.stop()
    touchListener.stop()
    windowManager?.commitRestingGeometry(clearBounds: true)
    compositorLoop.stop()
    desktopShellManager?.stop()
    statusBarWindow?.stopAutoRefresh()
    borderManager?.removeAllBorders()
    borderManager?.stopTrackingFocus()
    borderSnapshot.update(active: false, targetWID: nil)
    wsEventObserver?.stop()
    pushEventStream?.stop()

    // Restore symbolic hotkeys and native macOS tiling
    let restoredHotkeys = SymbolicHotkeyDisarmManager.shared.restoreAll()
    if !restoredHotkeys.isEmpty {
        print("[+] Restored \(restoredHotkeys.count) native symbolic hotkeys.")
    }
    _ = NativeTilingDisarmManager.shared.restore()
    print("[+] Restored native macOS tiling preferences.")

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
