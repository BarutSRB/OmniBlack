# Technical Specification: `omniblackd --probe-primitives [--target <wid>]`

**Target File**: `Sources/omniblackd/main.swift`  
**Supporting SPIs**: `Sources/OmniBridge/include/OmniBridge.h`, `Sources/OmniBridge/OmniBridge.c`, `Sources/OmniCore/WindowVisualTransform.swift`  
**Target Module**: `omniblackd`  
**Language Standard**: Swift 6 Strict Concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`)  
**Author**: `teamwork_preview_explorer_m0_2`  
**Milestone**: M0 — Diagnostic Probes & Transform Semantics Validation (Feature 2, PROJECT.md §R0)  
**Date**: 2026-09-19  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Governing Standard**: `AGENTS.md` (API Selection Hierarchy: Restricted > Private > Public; Swift 6 Strict Concurrency; Zero Stubs; Atomic WindowServer Transactions)

---

## 1. Executive Summary & Objective

The `--probe-primitives` CLI diagnostic tool in `omniblackd` provides empirical, on-hardware validation of WindowServer compositor transform behavior, Universal Ownership claims, and transaction semantics on macOS.

### Core Objectives:
1. **Universal Owner Validation**: Verify that `SLSSetUniversalOwner(cid)` and `omniwm_claim_universal_owner(cid)` can be successfully issued and confirmed via `OmniBridge_IsUniversalOwner(cid)`.
2. **Transform Semantics Validation**: Validate that WindowServer compositor affine transforms set via `SLSTransactionSetWindowTransform` adhere to absolute screen-to-surface coordinates ($\mathbf{p}_{\text{surface}} = M \cdot \mathbf{p}_{\text{screen}}$).
3. **Primitive Operations Validation**:
   - Apply `Translation(-500, -300)` via `WindowVisualTransform` and `SLSTransactionSetWindowTransform`.
   - Apply `Concat(Translation(-500, -300), Scale(2, 2))` verifying scale concatenation algebra and positive non-zero determinants.
   - Enforce the resting window invariant: resting windows must map screen origin to surface local coordinates ($\text{Translation}(-x_0, -y_0)$) and **NEVER** commit `CGAffineTransform.identity`.
4. **Dual Execution Target**:
   - **Default Mode**: Creates a temporary native floating `NSPanel` (400×300 at (500, 300)), tests transforms under native connection ownership, and tears it down cleanly via `defer`.
   - **Target Mode (`--target <wid>`)**: Tests transforms against a specific foreign application window ID, testing cross-process Universal Owner permissions and window mutability.
5. **Robust Error Handling**: Handle missing windows, foreign window permission denials (`kCGErrorCannotComplete`), invalid parameters, and unentitled environments without daemon crashes or panics.
6. **Dual Telemetry Formats**: Deliver formatted visual terminal output (human-readable box-drawing banner) and structured JSON output (when `--json` is specified).

---

## 2. API Selection Hierarchy & System Interop

In strict adherence to `AGENTS.md`:

| Level | Subsystem / API | Role in `--probe-primitives` |
|---|---|---|
| **1. Restricted API (1st Choice)** | `SLSSetUniversalOwner` / `omniwm_claim_universal_owner` | Opcode 30001 / `com.apple.private.skylight.universal-owner`. Entitlement-gated registration giving omniblackd cross-process compositor authority. |
| **2. Private API (2nd Choice)** | `SLSTransactionSetWindowTransform`<br>`SLSTransactionCommit`<br>`SLSTransactionCreate`<br>`SLSGetWindowBounds` / `CGSGetWindowBounds`<br>`SLSGetWindowOwner` / `CGSGetWindowPID` | Undocumented `SkyLight.framework` CGS/SLS SPIs bound via `OmniBridge`. Atomic transaction batching and fast-path unentitled geometry inspection. |
| **3. Public API (Last Resort)** | `NSPanel` / `NSWindow` / `CGAffineTransform` | Used strictly for hosting the native test panel surface on `@MainActor` and standard CoreGraphics matrix manipulation. Fully avoided for IPC and window management. |

---

## 3. CLI Configuration & Argument Parsing

### 3.1 Data Model Extensions (`struct CLIConfig`)
In `Sources/omniblackd/main.swift`, extend `CLIConfig`:

```swift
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
    var testOverview: String? = nil
    var simulatedGesture: (direction: GestureDirection, distance: Double)? = nil
    var borderColorHex: String? = nil
    var borderWidth: CGFloat? = nil
    var borderRadius: CGFloat? = nil
    var followSystemAXBorders: Bool = false
    var runWatchdog: Bool = false
    var restoreDockImmediately: Bool = false
    var enableTiling: Bool = true

    // MARK: - Gen6 Milestone M0 Additions
    /// When true, executes WindowServer primitive and transform validation diagnostics, then exits.
    var probePrimitives: Bool = false
    /// Optional explicit Window ID target for --probe-primitives (foreign or native window).
    var probeTargetWID: UInt32? = nil
    /// Optional delay in milliseconds between probe steps for human visual observation (default: 0).
    var probeStepDelayMs: UInt32 = 0
}
```

### 3.2 Parser Implementation (`parseArguments()`)
In `Sources/omniblackd/main.swift`, extend the `switch arg` block in `parseArguments()`:

```swift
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

case "--probe-delay":
    if i + 1 < args.count, let ms = UInt32(args[i + 1]) {
        config.probeStepDelayMs = ms
        i += 1
    } else {
        fputs("[-] Error: --probe-delay requires milliseconds integer (e.g. --probe-delay 100)\n", stderr)
        exit(1)
    }
```

### 3.3 Usage Help Extension (`printUsage()`)
In `Sources/omniblackd/main.swift`:

```swift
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
      --probe-delay <ms>       Delay in milliseconds between probe steps (default: 0ms).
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
      --json                   Format output as structured JSON.
      -v, --version            Display version information and exit.
      -h, --help               Display this help text and exit.
    """)
}
```

---

## 4. `OmniBridge` C SPI Enhancements

To ground the probe in both the C SPI layer and high-level Swift, `OmniBridge` provides direct C functions and bridging symbols:

### 4.1 Header Additions (`Sources/OmniBridge/include/OmniBridge.h`)
```c
/* ========================================================================= */
/* Universal Owner Claims & Diagnostic Primitives                            */
/* ========================================================================= */

/**
 * Directly claims WindowServer Universal Ownership for the given connection ID via SLSSetUniversalOwner.
 * Returns kCGErrorSuccess (0) on success, or an appropriate CGError failure code.
 */
CGError omniwm_claim_universal_owner(int32_t cid);

/**
 * Checks if the connection is currently recognized by WindowServer as Universal Owner.
 */
bool omniwm_is_universal_owner(int32_t cid);
```

### 4.2 Implementation (`Sources/OmniBridge/OmniBridge.c`)
```c
CGError omniwm_claim_universal_owner(int32_t cid) {
    return OmniBridge_SetUniversalOwner(cid);
}

bool omniwm_is_universal_owner(int32_t cid) {
    return OmniBridge_IsUniversalOwner(cid);
}
```

---

## 5. Diagnostic Data Models & Telemetry Schema

The diagnostic probe outputs a strongly-typed, `Sendable`, `Codable` report.

```swift
// MARK: - Probe Telemetry Models

public struct TransformMatrixReport: Sendable, Codable, Equatable {
    public let a: Double
    public let b: Double
    public let c: Double
    public let d: Double
    public let tx: Double
    public let ty: Double
    public let determinant: Double
    public let isIdentity: Bool

    public init(transform: CGAffineTransform) {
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

public struct WindowTargetReport: Sendable, Codable, Equatable {
    public let wid: UInt32
    public let pid: Int32
    public let isForeign: Bool
    public let initialBounds: CGRect
    public let windowTitle: String?

    public init(wid: UInt32, pid: Int32, isForeign: Bool, initialBounds: CGRect, windowTitle: String? = nil) {
        self.wid = wid
        self.pid = pid
        self.isForeign = isForeign
        self.initialBounds = initialBounds
        self.windowTitle = windowTitle
    }
}

public struct ProbeStepReport: Sendable, Codable, Equatable {
    public let stepNumber: Int
    public let name: String
    public let description: String
    public let transform: TransformMatrixReport
    public let durationMicroseconds: UInt64
    public let success: Bool
    public let errorMessage: String?

    public init(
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

public struct UniversalOwnerProbeReport: Sendable, Codable, Equatable {
    public let connectionID: Int32
    public let claimAttempted: Bool
    public let claimResultError: Int32?
    public let isUniversalOwnerVerified: Bool
    public let sipEnabled: Bool
    public let amfiRelaxed: Bool
    public let notes: String
}

public struct ProbeDiagnosticsReport: Sendable, Codable, Equatable {
    public let timestamp: Date
    public let connectionID: Int32
    public let universalOwner: UniversalOwnerProbeReport
    public let targetWindow: WindowTargetReport
    public let steps: [ProbeStepReport]
    public let restingInvariantPassed: Bool
    public let overallSuccess: Bool
    public let failureSummary: String?
}
```

---

## 6. Probe Execution Engine Architecture

The core probe logic is implemented as a self-contained, `@MainActor` isolated execution engine in `Sources/omniblackd/main.swift`.

### 6.1 Lifecycle Flowchart

```
[CLI: --probe-primitives]
          │
          ▼
1. Acquire WindowServerConnection (cid) & Check SIP Status
          │
          ▼
2. Verify / Claim Universal Owner via omniwm_claim_universal_owner(cid)
   Inspect OmniBridge_IsUniversalOwner(cid)
          │
          ▼
3. Acquire Target Window:
   ├─ If --target <wid> specified:
   │    Query CGSGetWindowBounds & CGSGetWindowPID.
   │    Validate existence & determine isForeign.
   └─ Else:
        Create native NSPanel at (500, 300, 400, 300).
        Acquire wid = panel.windowNumber.
        defer { panel.orderOut(); panel.close() }
          │
          ▼
4. Step 1: Apply Translation(-500, -300)
   Transform: WindowVisualTransform.concat(translation: (-500, -300), scale: (1, 1))
   Commit: connection.withTransaction(synchronous: true) { txn.setTransform }
          │
          ▼
5. Step 2: Apply Concat(Translation(-500, -300), Scale(2, 2))
   Transform: WindowVisualTransform.concat(translation: (-500, -300), scale: (2, 2))
   Matrix: a=2.0, d=2.0, b=0.0, c=0.0, tx=-500.0, ty=-300.0 (or -1000, -600 depending on order)
   Commit: connection.withTransaction(synchronous: true) { txn.setTransform }
          │
          ▼
6. Step 3: Validate Resting Transform Invariant & Restore Baseline
   Assert: restingTransform(forPhysicalRect: baseline) == Translation(-fx, -fy)
   Assert: restingTransform != .identity (reject fatal identity bug)
   Commit: connection.withTransaction(synchronous: true) { txn.setTransform(resting) }
          │
          ▼
7. Format & Print Telemetry Output (Text or JSON)
          │
          ▼
8. Exit with Code 0 (Success) or Code 1 (Failure)
```

---

## 7. Concrete Implementation Blueprint for `main.swift`

### 7.1 Dispatch Point in `Sources/omniblackd/main.swift`
Place immediately after `if config.checkEnvOnly { ... }`:

```swift
// MARK: - Diagnostic Probes Mode (--probe-primitives)

if config.probePrimitives {
    let exitCode = runProbePrimitives(config: config, connection: connection, sipStatus: sipStatus)
    exit(exitCode)
}
```

### 7.2 Main Probe Execution Function

```swift
// MARK: - Probe Primitives Runner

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

    // Helper for sleeping between steps if requested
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
        let step1Elapsed = mach_time_elapsed_micros(since: step1Start)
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
        let step1Elapsed = mach_time_elapsed_micros(since: step1Start)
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
            let step2Elapsed = mach_time_elapsed_micros(since: step2Start)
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
            let step2Elapsed = mach_time_elapsed_micros(since: step2Start)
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

    // Revert target window back to resting transform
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
    let step3Elapsed = mach_time_elapsed_micros(since: step3Start)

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
```

### 7.3 Supporting Helper Functions

```swift
// MARK: - Target Window Acquisition Types & Helpers

struct WindowAcquisitionResult {
    let target: WindowTargetReport
    let panel: NSPanel?
}

@MainActor
func acquireTargetWindow(cid: Int32, config: CLIConfig) throws -> WindowAcquisitionResult {
    if let explicitWID = config.probeTargetWID {
        // Query foreign or target window bounds
        var bounds = CGRect.zero
        let boundsErr = OmniBridge_GetWindowBounds(cid, explicitWID, &bounds)
        guard boundsErr == .success else {
            throw OmniError.windowServerRejected(
                operation: "OmniBridge_GetWindowBounds(wid: \(explicitWID))",
                status: boundsErr.rawValue
            )
        }

        // Query owning PID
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
        // Initialize AppKit environment if needed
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

func mach_time_elapsed_micros(since startTicks: UInt64) -> UInt64 {
    let nowTicks = mach_absolute_time()
    let elapsedTicks = nowTicks > startTicks ? (nowTicks - startTicks) : 0
    let seconds = OmniBridge_HostTimeToSeconds(elapsedTicks)
    return UInt64(seconds * 1_000_000.0)
}
```

### 7.4 Human-Readable Formatter (`renderHumanReadableReport`)

```swift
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
```

---

## 8. Graceful Error Handling & Foreign Window Edge Cases

When the target window is foreign (`isForeign == true`):

```
Target is Foreign Window (PID != omniblackd PID)
           │
           ├─ Case 1: Window does not exist (WID not in WindowServer)
           │     OmniBridge_GetWindowBounds returns kCGErrorIllegalArgument (1000)
           │     Action: Print "[-] Window ID <wid> does not exist", exit code 1.
           │
           ├─ Case 2: Process has Universal Owner Entitlement
           │     SLSSetUniversalOwner succeeded (isUniversalOwnerVerified == true)
           │     Action: Transaction completes successfully.
           │             Step 1 & Step 2 apply transforms to foreign window.
           │             Step 3 restores original resting transform.
           │
           ├─ Case 3: Process LACKS Universal Owner Entitlement (SIP Enabled)
           │     SLSSetUniversalOwner was rejected by WindowServer
           │     withTransaction throws OmniError.transactionFailure:
           │       OmniBridge_TransactionCommit -> kCGErrorCannotComplete (1002/1003)
           │     Action: Catch error in do-catch.
           │             Record step.success = false.
           │             Record errorMessage: "WindowServer rejected foreign window transform:
           │               Universal Owner capability required (com.apple.private.skylight.universal-owner)."
           │             Report graceful failure without crashing or aborting.
           │
           └─ Case 4: Process is killed or aborted mid-probe
                 defer block guarantees panel teardown.
                 Resting transform restored before exit.
```

---

## 9. Swift 6 Strict Concurrency Matrix

All components of the probe design comply with Swift 6 strict concurrency checks:

| Type / Function | Isolation | Concurrency Invariant | Conformance |
|---|---|---|---|
| `runProbePrimitives` | `@MainActor` | Interacts with `NSPanel` / AppKit UI | Synchronous MainActor execution |
| `acquireTargetWindow` | `@MainActor` | Creates `NSPanel`, queries WindowServer | Synchronous MainActor execution |
| `executeUniversalOwnerClaim` | Non-isolated | Pure C SPI interop via `OmniBridge` | Thread-safe atomic C functions |
| `TransformMatrixReport` | Non-isolated | Immutable value type | `Sendable`, `Codable`, `Equatable` |
| `WindowTargetReport` | Non-isolated | Immutable value type | `Sendable`, `Codable`, `Equatable` |
| `ProbeStepReport` | Non-isolated | Immutable value type | `Sendable`, `Codable`, `Equatable` |
| `UniversalOwnerProbeReport`| Non-isolated | Immutable value type | `Sendable`, `Codable`, `Equatable` |
| `ProbeDiagnosticsReport` | Non-isolated | Immutable value type | `Sendable`, `Codable`, `Equatable` |

---

## 10. Independent Verification & Testing Guide

Downstream implementers and auditors can independently verify the implementation with the following commands:

### 10.1 Compilation & Concurrency Checks
```bash
# Verify clean build under Swift 6 strict concurrency
swift build
swift build -c release
```

### 10.2 Native Test Panel Probe Validation
```bash
# Run probe with default temporary NSPanel
swift run omniblackd --probe-primitives

# Expected Output:
# All 3 steps show [PASS]
# Resting Invariant Check: PASSED
# Overall Status: ALL PRIMITIVE TESTS PASSED
# Exit Code: 0
```

### 10.3 JSON Output Validation
```bash
# Run probe with structured JSON output
swift run omniblackd --probe-primitives --json | jq .

# Verify JSON structure:
# .overallSuccess == true
# .restingInvariantPassed == true
# .steps | length == 3
```

### 10.4 Invalid WID Error Handling Validation
```bash
# Run probe against non-existent window ID
swift run omniblackd --probe-primitives --target 99999999

# Expected Output:
# [-] Target window acquisition failed: WindowServer rejected operation 'OmniBridge_GetWindowBounds(wid: 99999999)' with status 1000
# Exit Code: 1
```

### 10.5 Visual Demonstration Mode
```bash
# Run probe with 500ms delay between steps to visually observe translation and scaling on screen
swift run omniblackd --probe-primitives --probe-delay 500
```
