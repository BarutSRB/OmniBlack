import Foundation
import OmniCore
import OmniBridge

// MARK: - CLI Configuration

struct WatchdogCLIConfig {
    var daemonPath: String = ""
    var daemonArgs: [String] = []
    var targetPID: pid_t? = nil
    var autoRestart: Bool = true
    var maxRestarts: Int = 3
    var restartWindow: TimeInterval = 30.0
    var restoreDockOnAbnormalExit: Bool = true
    var restoreDockOnCleanExit: Bool = false
    var dockScriptPath: String? = nil
    var checkPortsOnly: Bool = false
    var restoreDockImmediately: Bool = false
    var dryRun: Bool = false
}

func printUsage() {
    print("""
    Usage: omniblack-watchdog [OPTIONS] [-- DAEMON_ARGS...]

    OmniBlack Resilient Watchdog Supervisor & Fail-Safe Recovery Daemon
    Monitors omniblackd, catches abnormal termination, recovers Mach IPC ports,
    and restores Apple's Dock to prevent display lockout.

    Options:
      --daemon <path>          Path to omniblackd binary (defaults to searching bundle/system).
      --pid <pid>              Attach to and monitor existing running omniblackd process by PID.
      --no-auto-restart        Do not restart omniblackd on abnormal crash (only restore Dock).
      --max-restarts <N>       Maximum consecutive restarts within window (default: 3).
      --restart-window <sec>   Time window for restart budget in seconds (default: 30.0).
      --restore-dock           Immediately trigger Apple Dock restoration and exit.
      --restore-on-exit        Restore Apple Dock on clean exit as well as abnormal termination.
      --dock-script <path>     Explicit path to dock_unload.sh helper script.
      --check-ports            Probe Mach bootstrap com.apple.dock.server status and exit.
      --dry-run                Perform watchdog supervision without executing Dock restoration commands.
      -v, --version            Display version information and exit.
      -h, --help               Display this help text and exit.

    Examples:
      omniblack-watchdog --daemon .build/release/omniblackd -- --status-bar
      omniblack-watchdog --pid 12345
      omniblack-watchdog --restore-dock
    """)
}

func parseArgs() -> WatchdogCLIConfig {
    var config = WatchdogCLIConfig()
    let args = CommandLine.arguments
    var i = 1

    while i < args.count {
        let arg = args[i]
        if arg == "--" {
            // Trailing args are passed directly to omniblackd
            config.daemonArgs = Array(args[(i + 1)...])
            break
        }

        switch arg {
        case "--daemon":
            if i + 1 < args.count {
                config.daemonPath = args[i + 1]
                i += 1
            } else {
                fputs("[!] --daemon requires a file path\n", stderr)
                exit(1)
            }
        case "--pid":
            if i + 1 < args.count, let pid = Int32(args[i + 1]) {
                config.targetPID = pid
                i += 1
            } else {
                fputs("[!] --pid requires an integer PID\n", stderr)
                exit(1)
            }
        case "--no-auto-restart":
            config.autoRestart = false
        case "--max-restarts":
            if i + 1 < args.count, let n = Int(args[i + 1]) {
                config.maxRestarts = n
                i += 1
            } else {
                fputs("[!] --max-restarts requires an integer\n", stderr)
                exit(1)
            }
        case "--restart-window":
            if i + 1 < args.count, let w = Double(args[i + 1]) {
                config.restartWindow = w
                i += 1
            } else {
                fputs("[!] --restart-window requires a number in seconds\n", stderr)
                exit(1)
            }
        case "--restore-dock":
            config.restoreDockImmediately = true
        case "--restore-on-exit":
            config.restoreDockOnCleanExit = true
        case "--dock-script":
            if i + 1 < args.count {
                config.dockScriptPath = args[i + 1]
                i += 1
            } else {
                fputs("[!] --dock-script requires a file path\n", stderr)
                exit(1)
            }
        case "--check-ports":
            config.checkPortsOnly = true
        case "--dry-run":
            config.dryRun = true
        case "-v", "--version":
            print("omniblack-watchdog 0.1.0 — Resilient Fail-Safe Supervisor for OmniBlack")
            exit(0)
        case "-h", "--help":
            printUsage()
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

// MARK: - Main Execution

let cli = parseArgs()

// Diagnostic Mach Port Check
if cli.checkPortsOnly {
    print("==> Probing Mach bootstrap service '\(DOCK_SERVICE_NAME)'...")
    let status = FailSafeRecovery.probeMachService(DOCK_SERVICE_NAME)
    if status == KERN_SUCCESS {
        print("[+] Service '\(DOCK_SERVICE_NAME)' is active and responding to bootstrap look up.")
    } else if status == KERN_NAME_EXISTS {
        print("[!] Service '\(DOCK_SERVICE_NAME)' is in DEAD NAME state (previous daemon terminated abnormally).")
    } else {
        print("[-] Service '\(DOCK_SERVICE_NAME)' is NOT registered in bootstrap namespace (code: \(status)).")
    }
    exit(0)
}

// Immediate Dock Restoration
if cli.restoreDockImmediately {
    print("==> Triggering emergency Apple Dock restoration...")
    let ok = FailSafeRecovery.restoreAppleDock(scriptPath: cli.dockScriptPath, dryRun: cli.dryRun)
    if ok {
        print("[+] Apple Dock restoration command issued successfully.")
        exit(0)
    } else {
        fputs("[-] Failed to execute Apple Dock restoration.\n", stderr)
        exit(1)
    }
}

let supervisorConfig = WatchdogConfig(
    daemonPath: cli.daemonPath,
    daemonArguments: cli.daemonArgs,
    autoRestart: cli.autoRestart,
    maxRestarts: cli.maxRestarts,
    restartWindowSeconds: cli.restartWindow,
    restoreDockOnAbnormalExit: cli.restoreDockOnAbnormalExit,
    restoreDockOnCleanExit: cli.restoreDockOnCleanExit,
    dockScriptPath: cli.dockScriptPath,
    serviceName: DOCK_SERVICE_NAME,
    dryRun: cli.dryRun
)

let supervisor = WatchdogSupervisor(config: supervisorConfig)

print("""
╔══════════════════════════════════════════════════════════════════════╗
║                OmniBlack Resilient Watchdog Supervisor               ║
╚══════════════════════════════════════════════════════════════════════╝
Auto-Restart:         \(cli.autoRestart ? "ENABLED (max \(cli.maxRestarts) in \(cli.restartWindow)s)" : "DISABLED")
Fail-Safe Dock:       \(cli.restoreDockOnAbnormalExit ? "RECOVERY ACTIVE" : "DISABLED")
Restore on Clean Exit:\(cli.restoreDockOnCleanExit ? "YES" : "NO")
""")

// Signal handling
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

// Run Mode
Task {
    if let pid = cli.targetPID {
        print("[*] Monitoring existing daemon PID \(pid)...")
        let reason = await supervisor.monitorPID(pid)
        print("[*] Monitored daemon PID \(pid) terminated: \(reason)")
        _ = await supervisor.handleTermination(reason)
        exit(reason.exitCode)
    } else {
        print("[*] Spawning and supervising omniblackd...")
        let exitCode = await supervisor.runSupervisorLoop()
        print("[*] Supervisor loop concluded with exit code: \(exitCode)")
        exit(exitCode)
    }
}

dispatchMain()
