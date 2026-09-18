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
    var simulateOwner: Bool = false
    var jsonOutput: Bool = false
}

func parseArguments() -> CLIConfig {
    var config = CLIConfig()
    let args = CommandLine.arguments

    for arg in args.dropFirst() {
        switch arg {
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
        case "--simulate-owner":
            config.simulateOwner = true
        case "--json":
            config.jsonOutput = true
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
    }
    return config
}

func printUsage() {
    print("""
    Usage: omniblackd [OPTIONS]

    OmniBlack — Standalone macOS Tiling Window Manager & Universal Owner Desktop Shell
    (The Hyprland of macOS)

    Options:
      --check-env              Inspect host environment (SIP, AMFI, Dock status, TCC) and exit.
      --dry-run                Perform startup initialization without claiming Universal Owner.
      --no-mach-dummy          Disable Mach IPC dummy responder for com.apple.dock.server.
      --no-universal-owner     Skip claiming SLSSetUniversalOwner.
      --desktop-shell          Spawn native dark desktop wallpaper window at kCGDesktopWindowLevel.
      --simulate-owner         Simulate Universal Owner state without kernel entitlement.
      --json                   Format check-env output as structured JSON.
      -v, --version            Display version information and exit.
      -h, --help               Display this help text and exit.
    """)
}

// MARK: - Main Execution

let config = parseArguments()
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

// 3. Initialize Hyprland Physics Engine
let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
print("[+] Hyprland-style spring physics engine initialized (120Hz/ProMotion ready).")

// 4. Setup Signal Handling
let sigSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigSource.setEventHandler {
    print("\n[*] Received SIGINT. Shutting down OmniBlack cleanly...")
    Task {
        await machServer.stop()
        exit(0)
    }
}
signal(SIGINT, SIG_IGN)
sigSource.resume()

// 5. Desktop Shell (Optional UI Window)
if config.enableDesktopShell {
    print("[*] Initializing OmniBlack Desktop Shell...")
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    Task { @MainActor in
        for screen in NSScreen.screens {
            let shellWindow = DesktopShellWindow(screen: screen)
            shellWindow.orderFront(nil)
        }
        print("[+] Desktop shell surfaces presented across \(NSScreen.screens.count) display(s).")
    }
    app.run()
} else {
    print("[+] OmniBlack core daemon running. Press Ctrl+C to terminate.")
    RunLoop.main.run()
}
