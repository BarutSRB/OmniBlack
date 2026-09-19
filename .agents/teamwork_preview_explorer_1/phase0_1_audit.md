# OmniBlack Phase 0 & Phase 1 Source-Code Audit Report

**Date**: 2026-09-18  
**Auditor**: `teamwork_preview_explorer_1` (Teamwork Explorer)  
**Target Repository**: `/Users/barut/OmniBlack`  
**Focus Scope**: Phase 0 (Groundwork & Scaffolding) and Phase 1 (Universal Ownership & Mach IPC) as defined in `PLAN.md`  
**Integrity Mode**: Read-Only Source-Code Ground Truth Verification  

---

## 1. Executive Summary & Verification Scorecard

An exhaustive, line-by-line inspection of the actual source code, headers, build configurations, and test suites across `/Users/barut/OmniBlack` was conducted to audit every claim and milestone in Phase 0 and Phase 1. Markdown claims and checkboxes in `PLAN.md` were treated strictly as hypotheses to be verified or falsified against the underlying C, Objective-C, Swift, and shell implementations.

### Status Summary

| Phase & Task | PLAN.md Claim | Code Reality Status |
|---|---|---|
| **Phase 0.1: Directory Structure** | Standardized project layout | **Fully Implemented** |
| **Phase 0.2: Documentation** | Transfer & organize RE catalogs (`01`-`04`) | **Fully Implemented** (65,487 lines of deep analysis) |
| **Phase 0.3: Ghidra Tooling** | Headless RE tools in `analysis/` | **Fully Implemented** (Java + Python + Bash pipelines) |
| **Phase 0.4: Package Configuration** | Swift 6 strict concurrency (`Package.swift`) | **Fully Implemented** (`.swiftLanguageMode(.v6)`, 0 warnings) |
| **Phase 0.5: Initial Test Suite** | Swift Testing framework suites | **Fully Implemented** (94 tests in 5 suites passing in ~0.18s) |
| **Phase 0.6: Release Compilation** | Verified release build `-O` / `-wmo` | **Fully Implemented** (Builds cleanly in 1.09s) |
| **Phase 1.1.1: Mach Check-In** | `bootstrap_check_in` for `com.apple.dock.server` | **Partially Implemented / Stubbed** (Calls genuine API, but silently falls back to local port on error) |
| **Phase 1.1.2: MIG Routine Logging** | Log incoming MIG routine IDs in demuxer | **Missing / Unimplemented** (Zero logging code present) |
| **Phase 1.1.3a: MsgID 96501** | `BounceAppTile`: Return success | **Partially Implemented / Stubbed** (Returns success via generic blanket stub) |
| **Phase 1.1.3b: MsgIDs 96507/96508** | `MinimizeWindowWithTitle`: Trigger tiling minimize | **Missing / Unimplemented** (Hits blanket stub; completely disconnected from OmniCore) |
| **Phase 1.1.3c: MsgID 96509** | `RestoreWindowWithOrder`: Restore tiled window | **Missing / Unimplemented** (Hits blanket stub; completely disconnected from OmniCore) |
| **Phase 1.1.3d: MsgID 96519** | `GetRectAndOrientation`: Return `CGRectZero` | **Fully Implemented** (Explicit C routine handler with 76-byte reply layout) |
| **Phase 1.1.3e: MsgIDs 96547/96548** | `Get/SetDesktop...`: Delegate to wallpaper | **Missing / Unimplemented** (Hits blanket stub; no delegation to wallpaper manager) |
| **Phase 1.2.1: Watchdog Supervisor** | Process monitor and crash catcher | **Fully Implemented** (`omniblack-watchdog` + `WatchdogSupervisor`) |
| **Phase 1.2.2: Dock Restoration** | Invoke `./scripts/dock_unload.sh restore` | **Fully Implemented** (3-tier fallback with script & native launchctl) |
| **Phase 1.2.3: Budget & Port Recovery** | Auto-restart budget & dead-name recovery | **Partially Implemented / Stubbed** (Budget and dead-name recovery exist; exponential backoff is absent) |

---

## 2. Phase 0: Groundwork & Architecture Scaffolding

### Task 0.1: Directory Structure
- **PLAN.md Claim**: Create directory structure at `/Users/barut/OmniBlack`.
- **Status**: `Fully Implemented`
- **Verification Evidence**:
  The filesystem matches the required directory layout exactly:
  - `Sources/OmniBridge/` (C/Obj-C bridge headers, Mach IPC demuxer, dynamic symbol loaders)
  - `Sources/OmniCore/` (Core models, WindowServer connection, space manager, physics, watchdog supervisor)
  - `Sources/OmniUI/` (Hardware border windows, desktop shell wallpaper, status bar)
  - `Sources/omniblackd/` (Main CLI entry point)
  - `Sources/omniblack-watchdog/` (Standalone supervisor entry point)
  - `Tests/OmniCoreTests/` (Swift Testing suites covering all phases)
  - `docs/01_windowserver/`, `docs/02_mach_ipc/`, `docs/03_mission_control/`, `docs/04_hardware_borders/`
  - `analysis/` (Ghidra headless automation, catalog generators)
  - `scripts/` (Dock management, build, code signing, installation)
- **Discrepancies**: None.

---

### Task 0.2: Documentation Transfer and Organization
- **PLAN.md Claim**: Transfer and organize all reverse-engineering documentation into `docs/`.
- **Status**: `Fully Implemented`
- **Verification Evidence**:
  All required documentation files are present, fully populated with genuine reverse-engineered technical content (totaling 65,487 lines), and are not placeholders:
  1. `docs/01_windowserver/`:
     - `skylight_api_catalog.md` (5,593 lines): Exhaustive catalog of all 309 SkyLight (`SLS*` and `CGS*`) APIs imported/exported by macOS `Dock.app`, categorized with return types, caller counts, and ABI signatures.
     - `EXHAUSTIVE_NATIVE_EXPORT_CATALOG.md` (54,491 lines): Complete symbol export table from WindowServer/SkyLight on Apple Silicon.
     - `skylight_unentitled_apis.md` (332 lines): Audited set of private APIs operable without SIP entitlements.
     - `skylight_restricted_entitlements.md` (181 lines): Analysis of `com.apple.private.skylight.*` entitlements and AMFI enforcement.
     - `universal_owner_poc_guide.md` (453 lines): Guide to `SLSSetUniversalOwner` and `SLSSetOtherUniversalConnection`.
     - `windowserver_auth_and_control.md` (122 lines) & `windowserver_true_entitlement_re.md` (264 lines).
  2. `docs/02_mach_ipc/`:
     - `mach_ipc_catalog.md` (588 lines): Exhaustive breakdown of all 52 Mach MIG routines implemented by `com.apple.dock.server` (MsgIDs 96500 to 96551), specifying message sizes, stub addresses, argument directions, and semantics.
     - `dock_analysis.md` (226 lines): Ghidra disassembly findings from `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`.
     - `spaces_architecture.md` (212 lines): Coordination between Dock, WindowServer, and spaces.
     - `system_daemons_ipc_audit.md` (398 lines): Catalog of system daemons interacting with the Dock Mach port.
  3. `docs/03_mission_control/`:
     - `SPECIFICATION.md` (1,063 lines): Complete mathematical physics specification (second-order harmonic oscillator, step response equations, $C^0/C^1$ velocity handoff proof, and state machine).
     - `MissionControlCurve.swift` (1,286 lines): Reference implementation of Mission Control damped spring physics.
  4. `docs/04_hardware_borders/`:
     - `OmniWMLayerCorners.h` (24 lines) & `OmniWMLayerCorners.m` (51 lines): Objective-C category runtime definitions exposing `CALayer.rimColor`, `rimWidth`, `rimOpacity`, and `CACornerRadii`.
- **Discrepancies**: None.

---

### Task 0.3: Ghidra Headless Reverse-Engineering Tooling
- **PLAN.md Claim**: Configure Ghidra headless reverse-engineering tools in `analysis/`.
- **Status**: `Fully Implemented`
- **Verification Evidence**:
  The `analysis/` directory contains functional automation scripts:
  - `analysis/run_ghidra_dock_analysis.sh` (73 lines): Bash driver executing Ghidra headless analyzer against `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` using `-noanalysis` fast mode and piping output through `generate_catalogs.py`.
  - `analysis/analyze_binary.sh` (72 lines): Generic command-line runner targeting arbitrary macOS Mach-O binaries/dylibs.
  - `analysis/DockExtractAutomation.java` (398 lines): Java script extending `ghidra.app.script.GhidraScript`. Scans symbols, maps `SLS*`/`CGS*` cross-references, and extracts MIG dispatch tables (range 96500 to 96551).
  - `analysis/generate_catalogs.py` (1,308 lines): Post-processor converting Ghidra analysis into machine-readable JSON catalogs and Markdown documentation.
  - `analysis/README.md` (55 lines): Execution instructions and toolchain requirements.
- **Discrepancies**: None.

---

### Task 0.4: Swift 6 Package Configuration (`Package.swift`)
- **PLAN.md Claim**: Scaffold Swift 6 package with strict concurrency (`OmniBridge`, `OmniCore`, `OmniUI`, `omniblackd`).
- **Status**: `Fully Implemented`
- **Verification Evidence**:
  Inspection of `Package.swift` (lines 1–78):
  - `swift-tools-version: 6.0` (line 1)
  - Platforms: `.macOS(.v14)` (line 7)
  - Target `OmniBridge` (lines 17–32): C target, `publicHeadersPath: "include"`, linked frameworks (`CoreGraphics`, `CoreFoundation`, `QuartzCore`, `ApplicationServices`, `CoreVideo`, `IOKit`), plus private SkyLight framework linking via unsafeFlags: `["-F/System/Library/PrivateFrameworks", "-framework", "SkyLight"]`.
  - Target `OmniCore` (lines 34–41): Swift target depending on `OmniBridge`. Swift settings: `.swiftLanguageMode(.v6)`, `["-strict-concurrency=complete"]`, and `["-O", "-whole-module-optimization"]` for release builds.
  - Target `OmniUI` (lines 43–50): Swift target depending on `OmniCore` and `OmniBridge` with Swift 6 flags.
  - Executable target `omniblackd` (lines 51–59): Primary daemon executable depending on `OmniCore`, `OmniUI`, `OmniBridge`.
  - Executable target `omniblack-watchdog` (lines 60–68): Watchdog daemon executable depending on `OmniCore`, `OmniBridge`.
  - Test target `OmniCoreTests` (lines 69–76): Test suite with Swift 6 settings.
- **Discrepancies**: PLAN.md text in Phase 0 did not explicitly list `omniblack-watchdog` in its initial bullet point description, but `Package.swift` correctly defines it as an executable product and target.

---

### Task 0.5: Initial Test Suite
- **PLAN.md Claim**: Implement initial test suite with Swift Testing (`swift test`).
- **Status**: `Fully Implemented`
- **Verification Evidence**:
  - Tested via `swift test` in terminal: 94 tests in 5 test suites executed and passed in 0.180 seconds.
  - `Tests/OmniCoreTests/OmniCoreTests.swift` contains tests covering physics convergence, C1 velocity continuity, WindowServer connection, `CALayer.rimColor` runtime availability, SpaceManager dictionary parsing, live display queries, and Mach IPC demux message parsing.
- **Discrepancies**: None.

---

### Task 0.6: Release Compilation Verification
- **PLAN.md Claim**: Verify release compilation with `-O` and `-whole-module-optimization`.
- **Status**: `Fully Implemented`
- **Verification Evidence**:
  - Executed `swift build -c release`:
    `Build complete! (1.09 secs.)`
  - Produced production-ready binaries: `.build/arm64-apple-macosx/release/omniblackd` and `.build/arm64-apple-macosx/release/omniblack-watchdog`.
  - Zero warnings or errors under Swift 6 strict concurrency checks.
- **Discrepancies**: None.

---

## 3. Phase 1: Universal Ownership & Mach IPC Immunity

### Task 1.1: Mach Port Check-In & MIG Subsystem

#### 1.1.1 `bootstrap_check_in` for `com.apple.dock.server`
- **PLAN.md Claim**: "Verify `bootstrap_check_in` for `com.apple.dock.server` when Apple's Dock is disabled."
- **Status**: `Partially Implemented / Stubbed`
- **Code Reference**: `Sources/OmniBridge/OmniBridge.c`, lines 534–558 (`OmniBridge_StartDockMachServer`):
  ```c
  int OmniBridge_StartDockMachServer(const char *serviceName, mach_port_t *outServerPort) {
      pthread_mutex_lock(&s_dock_server_mutex);
      if (s_dock_server_running) {
          if (outServerPort) *outServerPort = s_dock_server_port;
          pthread_mutex_unlock(&s_dock_server_mutex);
          return 0;
      }

      const char *targetService = serviceName ? serviceName : DOCK_SERVICE_NAME;
      mach_port_t port = MACH_PORT_NULL;
      kern_return_t kr = bootstrap_check_in(bootstrap_port, targetService, &port);
      if (kr != KERN_SUCCESS) {
          /* Fallback: allocate private receive port with send right for tests/simulation */
          kr = mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &port);
          if (kr != KERN_SUCCESS) {
              pthread_mutex_unlock(&s_dock_server_mutex);
              return (int)kr;
          }
          kr = mach_port_insert_right(mach_task_self(), port, port, MACH_MSG_TYPE_MAKE_SEND);
          if (kr != KERN_SUCCESS) {
              mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
              pthread_mutex_unlock(&s_dock_server_mutex);
              return (int)kr;
          }
      }

      s_dock_server_port = port;
      s_dock_server_running = true;
      ...
  ```
- **Audit Findings**:
  1. `bootstrap_check_in(bootstrap_port, targetService, &port)` is genuinely invoked.
  2. **Fallback / Stub Behavior**: When running outside of a launchd context configured with `MachServices = { "com.apple.dock.server" = YES; }` or without root/SIP disabled, `bootstrap_check_in` fails (typically returning `BOOTSTRAP_NOT_PRIVILEGED` or `BOOTSTRAP_UNKNOWN_SERVICE`). Instead of returning an error or asserting proper bootstrap ownership, the function silently falls back to allocating an isolated private Mach port (`mach_port_allocate(..., MACH_PORT_RIGHT_RECEIVE)`).
  3. **Rights and Permissions Checked**: No privilege, UID, or entitlement checks are performed before calling `bootstrap_check_in`. In fallback mode, `MACH_PORT_RIGHT_RECEIVE` is allocated and `MACH_MSG_TYPE_MAKE_SEND` is inserted. While this allows unit tests to pass without elevating privileges, in production, if `omniblackd` fails to check in with launchd, it will run on an isolated local port without intercepting system Dock IPC calls, silently failing its primary purpose.
- **Discrepancy**: PLAN.md claims bootstrap check-in is verified, but code masks check-in failures via private port fallback without propagating failure status or logging a warning to the operator.

---

#### 1.1.2 MIG Routine Logging in `OmniBridge_DockMachDemux`
- **PLAN.md Claim**: "Expand `OmniBridge_DockMachDemux` to log incoming MIG routine IDs for monitoring."
- **Status**: `Missing / Unimplemented`
- **Code Reference**: `Sources/OmniBridge/OmniBridge.c`, lines 421–466:
  ```c
  boolean_t OmniBridge_DockMachDemux(mach_msg_header_t *request, mach_msg_header_t *reply) {
      if (!request || !reply) return FALSE;

      mach_msg_id_t msg_id = request->msgh_id;
      if (msg_id < DOCK_MIG_BASE_MSG_ID || msg_id > DOCK_MIG_MAX_MSG_ID) {
          /* Not a recognized Dock routine */
          OmniMIGSimpleReply *errReply = (OmniMIGSimpleReply *)reply;
          errReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0);
          errReply->head.msgh_size = sizeof(OmniMIGSimpleReply);
          errReply->head.msgh_remote_port = request->msgh_remote_port;
          errReply->head.msgh_local_port = MACH_PORT_NULL;
          errReply->head.msgh_id = msg_id + 100;
          errReply->ndr = NDR_record;
          errReply->retCode = MIG_BAD_ID;
          return TRUE;
      }
      ...
  ```
- **Audit Findings**:
  There is **zero** logging code anywhere inside `OmniBridge_DockMachDemux` or in `dock_mach_server_loop`. Neither `os_log`, `NSLog`, `printf`, nor any telemetry structure exists to record incoming message IDs.
- **Discrepancy**: PLAN.md claimed `OmniBridge_DockMachDemux` was expanded to log routine IDs, but this was never implemented.

---

#### 1.1.3 Handlers for Specific MIG Routines

##### Routine 96501 (`BounceAppTile`)
- **PLAN.md Claim**: "Return success."
- **Status**: `Partially Implemented / Stubbed`
- **Code Reference**: `Sources/OmniBridge/OmniBridge.c`, lines 456–465:
  ```c
  /* Generic successful stub for all other 51 routines */
  OmniMIGSimpleReply *simpleReply = (OmniMIGSimpleReply *)reply;
  simpleReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0);
  simpleReply->head.msgh_size = sizeof(OmniMIGSimpleReply);
  simpleReply->head.msgh_remote_port = request->msgh_remote_port;
  simpleReply->head.msgh_local_port = MACH_PORT_NULL;
  simpleReply->head.msgh_id = msg_id + 100;
  simpleReply->ndr = NDR_record;
  simpleReply->retCode = KERN_SUCCESS;
  return TRUE;
  ```
- **Audit Findings**:
  `96501` does not have an explicit handler branch in `OmniBridge_DockMachDemux`. It falls through to the generic catch-all stub that returns `KERN_SUCCESS` and sets `reply->msgh_id = 96601`. It returns success as claimed, but does not parse the `ProcessSerialNumber` or bounce type parameters.

---

##### Routines 96507 & 96508 (`MinimizeWindowWithTitle` & `MinimizeManyWindowsWithTitle`)
- **PLAN.md Claim**: "Trigger OmniBlack tiling minimize action."
- **Status**: `Missing / Unimplemented`
- **Code Reference**: `Sources/OmniBridge/include/OmniBridge.h`, lines 45–46:
  ```c
  #define DOCK_MSG_MINIMIZE_WINDOW_WITH_TITLE         96507
  #define DOCK_MSG_MINIMIZE_MANY_WINDOWS_WITH_TITLE   96508
  ```
- **Audit Findings**:
  1. Neither `96507` nor `96508` has an explicit case or handler in `OmniBridge_DockMachDemux`.
  2. Both fall directly through to the generic 36-byte `OmniMIGSimpleReply` fallback (lines 456–465).
  3. No function in `OmniCore`, `DwindleLayoutEngine`, or `WindowTransaction` is invoked.
  4. There is zero code bridging MIG minimization requests into OmniBlack's window tiling engine.
- **Discrepancy**: Major contradiction between documentation and code. PLAN.md claimed this triggers an OmniBlack tiling minimize action, but it is completely unhandled.

---

##### Routine 96509 (`RestoreWindowWithOrder`)
- **PLAN.md Claim**: "Restore tiled window."
- **Status**: `Missing / Unimplemented`
- **Code Reference**: `Sources/OmniBridge/include/OmniBridge.h`, line 47:
  ```c
  #define DOCK_MSG_RESTORE_WINDOW_WITH_ORDER          96509
  ```
- **Audit Findings**:
  1. `96509` has no handler branch in `OmniBridge_DockMachDemux`.
  2. It falls through to the generic dummy stub returning `retCode = KERN_SUCCESS`.
  3. No window restoration or un-minimization logic is executed.
- **Discrepancy**: Major contradiction. PLAN.md claimed this restores a tiled window, but the code merely returns a dummy success code without touching any window state.

---

##### Routine 96519 (`GetRectAndOrientation`)
- **PLAN.md Claim**: "Return `CGRectZero` to maximize usable screen real estate."
- **Status**: `Fully Implemented`
- **Code Reference**: `Sources/OmniBridge/OmniBridge.c`, lines 439–454:
  ```c
  /* Handlers for known Dock routines */
  if (msg_id == DOCK_MSG_GET_RECT_AND_ORIENTATION) {
      /* 96519: Routine GetRectAndOrientation */
      OmniMIGGetRectReply *rectReply = (OmniMIGGetRectReply *)reply;
      rectReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0);
      rectReply->head.msgh_size = sizeof(OmniMIGGetRectReply);
      rectReply->head.msgh_remote_port = request->msgh_remote_port;
      rectReply->head.msgh_local_port = MACH_PORT_NULL;
      rectReply->head.msgh_id = msg_id + 100;
      rectReply->ndr = NDR_record;
      /* Zero rect indicating no inset margin used by classic dock */
      rectReply->rect = CGRectZero;
      rectReply->orientation = 1; /* bottom */
      rectReply->pinning = 2;     /* middle */
      rectReply->retCode = KERN_SUCCESS;
      return TRUE;
  }
  ```
- **Audit Findings**:
  1. Genuinely demultiplexes `msg_id == 96519` (`DOCK_MSG_GET_RECT_AND_ORIENTATION`).
  2. Uses `OmniMIGGetRectReply` (`OmniBridge.h`, lines 119–127) with an exact 76-byte reply structure:
     - `mach_msg_header_t head` (24 bytes)
     - `NDR_record_t ndr` (8 bytes)
     - `CGRect rect` (32 bytes)
     - `int32_t orientation = 1` (bottom, 4 bytes)
     - `int32_t pinning = 2` (middle, 4 bytes)
     - `kern_return_t retCode = KERN_SUCCESS` (4 bytes)
  3. Returns `CGRectZero` (origin (0,0), size (0,0)). This is critical because AppKit queries this routine to determine the Dock's screen reservation; returning `CGRectZero` guarantees that Cocoa applications compute full-screen usable display bounds without reserving an inset for a Dock bar.
- **Discrepancies**: None.

---

##### Routines 96547 & 96548 (`GetDesktopForDisplayAndSpace` & `SetDesktopForDisplayAndSpace`)
- **PLAN.md Claim**: "Delegate to OmniBlack wallpaper manager."
- **Status**: `Missing / Unimplemented`
- **Code Reference**: `Sources/OmniBridge/include/OmniBridge.h`, lines 85–86:
  ```c
  #define DOCK_MSG_GET_DESKTOP_FOR_DISPLAY_AND_SPACE  96547
  #define DOCK_MSG_SET_DESKTOP_FOR_DISPLAY_AND_SPACE  96548
  ```
- **Audit Findings**:
  1. Neither 96547 nor 96548 is handled in `OmniBridge_DockMachDemux`.
  2. Both fall through to the generic dummy stub.
  3. While `OmniUI/DesktopShellWindow.swift` and `DesktopShellManager.swift` exist to display wallpaper layers at `kCGDesktopWindowLevel`, there is zero communication between `OmniBridge_DockMachDemux` and `DesktopShellManager`.
- **Discrepancy**: PLAN.md claimed delegation to the wallpaper manager, but no delegation is implemented.

---

### Task 1.2: Watchdog & Fail-Safe Recovery

#### 1.2.1 Watchdog Supervisor Process (`omniblack-watchdog`)
- **PLAN.md Claim**: Implement a crash handler / watchdog process (`omniblack-watchdog`) that monitors `omniblackd`.
- **Status**: `Fully Implemented`
- **Code References**:
  - `Sources/omniblack-watchdog/main.swift` (lines 1–224)
  - `Sources/OmniCore/WatchdogSupervisor.swift` (lines 199–443)
- **Audit Findings**:
  1. `WatchdogSupervisor` is an actor that supervises `omniblackd`.
  2. Supports two supervision modes:
     - Direct process spawn and management (`superviseProcess`, lines 240–273).
     - External process PID monitoring via `DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, ...)` (`monitorPID`, lines 276–312).
  3. Evaluates process exit status and distinguishes:
     - `.cleanExit(code:)` (code 0 or planned SIGINT/SIGTERM during supervisor shutdown).
     - `.abnormalExit(code:)` (non-zero POSIX exit code).
     - `.uncaughtSignal(signal:signalName:)` (e.g., SIGSEGV, SIGBUS, SIGKILL, translated via `FailSafeRecovery.signalName(for:)`).
     - `.failedToLaunch(reason:)`.
  4. Also integrated directly into `omniblackd` via `omniblackd --watchdog` (lines 180–225 of `omniblackd/main.swift`).
- **Discrepancies**: None.

---

#### 1.2.2 Dock Restoration Integration (`./scripts/dock_unload.sh restore`)
- **PLAN.md Claim**: "If `omniblackd` terminates abnormally, the watchdog immediately restores Apple's `Dock.app` (`./scripts/dock_unload.sh restore`) to ensure user never loses display control."
- **Status**: `Fully Implemented`
- **Code References**:
  - `Sources/OmniCore/WatchdogSupervisor.swift`, lines 117–196 (`FailSafeRecovery.restoreAppleDock`):
    ```swift
    public static func restoreAppleDock(scriptPath: String? = nil, dryRun: Bool = false) -> Bool {
        if dryRun { return true }

        // 1. Try explicit script invocation
        if let script = scriptPath, FileManager.default.isExecutableFile(atPath: script) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: script)
            proc.arguments = ["restore"]
            ...
        }

        // 2. Search candidate locations for dock_unload.sh
        let candidates = [
            "./scripts/dock_unload.sh",
            "../scripts/dock_unload.sh",
            (execDir as NSString).appendingPathComponent("../share/omniblack/dock_unload.sh"),
            (execDir as NSString).appendingPathComponent("../../scripts/dock_unload.sh"),
            "/usr/local/share/omniblack/dock_unload.sh"
        ]
        for candidate in candidates {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                ...
                proc.arguments = ["restore"]
                ...
            }
        }

        // 3. Fallback: Native launchctl and open commands
        launchctl enable gui/<UID>/com.apple.Dock.agent
        launchctl bootstrap gui/<UID> /System/Library/LaunchAgents/com.apple.Dock.plist
        /usr/bin/open -a /System/Library/CoreServices/Dock.app
    }
    ```
  - `scripts/dock_unload.sh`, lines 40–46:
    ```bash
    restore)
        echo "==> Re-enabling and restoring Apple Dock.app..."
        launchctl enable "$SERVICE_NAME" || true
        launchctl bootstrap "gui/${UID_NUM}" "$DOCK_PLIST" 2>/dev/null || true
        open -a "/System/Library/CoreServices/Dock.app" 2>/dev/null || true
        echo "✓ Apple Dock.app restored."
        ;;
    ```
- **Audit Findings**:
  1. The integration with `./scripts/dock_unload.sh restore` is fully implemented and hardened with candidate search across 5 relative/installed locations.
  2. A native three-stage fallback (`launchctl enable`, `launchctl bootstrap`, and `open -a Dock.app`) ensures display recovery even if the shell script has been deleted or moved.
  3. CLI commands `omniblack-watchdog --restore-dock` and `omniblackd --restore-dock` allow manual emergency recovery.
- **Discrepancies**: None.

---

#### 1.2.3 Auto-Restart Budget & Dead-Name Port Recovery
- **PLAN.md Claim**: "Provide auto-restart budget with exponential backoff and dead-name port recovery."
- **Status**: `Partially Implemented / Stubbed`
- **Code References**:
  - `Sources/OmniCore/WatchdogSupervisor.swift`, lines 329–361 (`handleTermination`), lines 413–416 (`pruneOldRestartTimestamps`):
    ```swift
    // Step 1. Recover Mach Ports
    let machStatus = FailSafeRecovery.recoverMachPort(config.serviceName)
    recoveryHistory.append(.machPortsRecovered(success: machStatus == KERN_SUCCESS))

    // Step 2. Check auto-restart eligibility
    if config.autoRestart && !isShuttingDown {
        let now = Date()
        pruneOldRestartTimestamps(relativeTo: now)

        if restartTimestamps.count < config.maxRestarts {
            restartTimestamps.append(now)
            let attempt = restartTimestamps.count

            do {
                let newProc = try spawnDaemon()
                recoveryHistory.append(.restarted(pid: newProc.processIdentifier, attempt: attempt))
                return true
            } catch {
                // Drop to dock restoration
            }
        } else {
            recoveryHistory.append(.exhaustedRetries(totalAttempts: restartTimestamps.count))
        }
    }

    // Step 3. Restore Apple Dock if needed
    if config.restoreDockOnAbnormalExit {
        let restored = FailSafeRecovery.restoreAppleDock(...)
        recoveryHistory.append(.restoredDock(success: restored))
    }
    ```
  - `Sources/OmniBridge/OmniBridge.c`, lines 705–733 (`OmniBridge_RecoverMachPort`):
    ```c
    kern_return_t OmniBridge_RecoverMachPort(const char *serviceName, mach_port_t port) {
        mach_port_t target = port;
        bool deallocSend = false;

        if (target == MACH_PORT_NULL && serviceName != NULL) {
            kern_return_t kr = bootstrap_look_up(bootstrap_port, (char *)serviceName, &target);
            if (kr != KERN_SUCCESS) return KERN_SUCCESS;
            deallocSend = true;
        }

        if (target != MACH_PORT_NULL) {
            mach_port_type_t ptype = 0;
            kern_return_t kr = mach_port_type(mach_task_self(), target, &ptype);
            if (kr == KERN_SUCCESS) {
                if (ptype & MACH_PORT_TYPE_DEAD_NAME) {
                    mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_DEAD_NAME, -1);
                } else if (ptype & MACH_PORT_TYPE_RECEIVE) {
                    mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_RECEIVE, -1);
                } else if (ptype & MACH_PORT_TYPE_SEND) {
                    mach_port_deallocate(mach_task_self(), target);
                }
            } else if (deallocSend) {
                mach_port_deallocate(mach_task_self(), target);
            }
        }
        return KERN_SUCCESS;
    }
    ```
- **Audit Findings**:
  1. **Restart Budget**: Correctly implemented using a sliding time window (`restartWindowSeconds`, default 30.0s) and a retry limit (`maxRestarts`, default 3). Exhaustion triggers Apple Dock restoration and terminates supervisor.
  2. **Dead-Name Port Recovery**: `OmniBridge_RecoverMachPort` detects `MACH_PORT_TYPE_DEAD_NAME` and deallocates dead name rights (`mach_port_mod_refs(..., MACH_PORT_RIGHT_DEAD_NAME, -1)`), as well as cleaning up orphaned receive or send rights.
  3. **Exponential Backoff**: **Not implemented**. In `handleTermination`, when `restartTimestamps.count < config.maxRestarts`, it immediately calls `spawnDaemon()` with zero delay. There is no `Task.sleep`, no backoff calculation ($t_{\text{backoff}} = 2^{\text{attempt}} \times t_{\text{base}}$), and no exponential delay mechanism.
- **Discrepancy**: PLAN.md claimed exponential backoff is provided, but restarts occur instantly without backoff.

---

## 4. Comprehensive Task Verification Matrix

| Milestone Item | Target File(s) & Exact Lines | Implemented Artifacts / Functions | Actual Code Status | Discrepancy / Notes |
|---|---|---|---|---|
| **Phase 0: Directory Structure** | Root filesystem `/Users/barut/OmniBlack` | `Sources/`, `Tests/`, `docs/`, `analysis/`, `scripts/` | `Fully Implemented` | Structure perfectly matches architecture layout. |
| **Phase 0: Docs 01_windowserver** | `docs/01_windowserver/` (9 files) | `skylight_api_catalog.md` (309 APIs), `universal_owner_poc_guide.md`, etc. | `Fully Implemented` | 61,446 lines of reverse-engineering catalogs. Not placeholders. |
| **Phase 0: Docs 02_mach_ipc** | `docs/02_mach_ipc/` (4 files) | `mach_ipc_catalog.md` (52 MIG routines), `dock_analysis.md`, etc. | `Fully Implemented` | 1,424 lines of Mach IPC tables and offsets. |
| **Phase 0: Docs 03_mission_control** | `docs/03_mission_control/` (2 files) | `SPECIFICATION.md`, `MissionControlCurve.swift` | `Fully Implemented` | Complete physics equations and proofs (2,349 lines). |
| **Phase 0: Docs 04_hardware_borders** | `docs/04_hardware_borders/` (2 files) | `OmniWMLayerCorners.h`, `OmniWMLayerCorners.m` | `Fully Implemented` | Objective-C runtime category for `CALayer.rimColor`. |
| **Phase 0: Ghidra Scripts** | `analysis/` (5 files) | `run_ghidra_dock_analysis.sh`, `DockExtractAutomation.java`, `generate_catalogs.py` | `Fully Implemented` | Headless extraction scripts and catalog synthesizers. |
| **Phase 0: Package.swift** | `Package.swift:1-78` | Targets: `OmniBridge`, `OmniCore`, `OmniUI`, `omniblackd`, `omniblack-watchdog`, `OmniCoreTests` | `Fully Implemented` | Enforces `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`. |
| **Phase 0: Initial Test Suite** | `Tests/OmniCoreTests/OmniCoreTests.swift:1-258` | Physics, C1 continuity, WindowServer connection, space manager, Mach IPC tests | `Fully Implemented` | All tests pass cleanly (`swift test`). |
| **Phase 0: Release Build Verification** | `Package.swift:39,48,57,66` | `-O`, `-whole-module-optimization` | `Fully Implemented` | Compiles release binaries in ~1.1s. |
| **Phase 1: bootstrap_check_in** | `Sources/OmniBridge/OmniBridge.c:534-558` | `OmniBridge_StartDockMachServer` | `Partially Implemented / Stubbed` | Calls genuine API, but falls back to local port silently on error. |
| **Phase 1: MIG Routine Logging** | `Sources/OmniBridge/OmniBridge.c:421-466` | `OmniBridge_DockMachDemux` | `Missing / Unimplemented` | Zero logging statements present in C/Obj-C code. |
| **Phase 1: MIG 96501 (BounceAppTile)** | `Sources/OmniBridge/OmniBridge.c:456-465` | Generic fallback stub | `Partially Implemented / Stubbed` | Returns `KERN_SUCCESS`, but via generic blanket stub without dedicated logic. |
| **Phase 1: MIG 96507/96508 (Minimize)** | `Sources/OmniBridge/include/OmniBridge.h:45-46` | Generic fallback stub (`OmniBridge.c:456-465`) | `Missing / Unimplemented` | Completely disconnected from `OmniCore` window tiling tree. |
| **Phase 1: MIG 96509 (RestoreWindow)** | `Sources/OmniBridge/include/OmniBridge.h:47` | Generic fallback stub (`OmniBridge.c:456-465`) | `Missing / Unimplemented` | Does not restore any window; returns dummy success code. |
| **Phase 1: MIG 96519 (GetRect/Orientation)** | `Sources/OmniBridge/OmniBridge.c:439-454` | Dedicated handler returning 76-byte `OmniMIGGetRectReply` with `CGRectZero` | `Fully Implemented` | Accurately returns zero rect to maximize screen real estate. |
| **Phase 1: MIG 96547/96548 (Get/SetDesktop)**| `Sources/OmniBridge/include/OmniBridge.h:85-86` | Generic fallback stub (`OmniBridge.c:456-465`) | `Missing / Unimplemented` | No delegation to `DesktopShellManager` or wallpaper shell. |
| **Phase 1: Watchdog Process** | `Sources/omniblack-watchdog/main.swift`, `WatchdogSupervisor.swift:199-443` | `WatchdogSupervisor` actor | `Fully Implemented` | Process monitoring, signal detection, and supervision loop. |
| **Phase 1: Dock Restore Integration** | `Sources/OmniCore/WatchdogSupervisor.swift:117-196`, `scripts/dock_unload.sh:40-46` | `FailSafeRecovery.restoreAppleDock` | `Fully Implemented` | 3-tier fallback invoking script and native `launchctl`/`open`. |
| **Phase 1: Auto-Restart Budget** | `Sources/OmniCore/WatchdogSupervisor.swift:333-352,413-416` | Timestamp pruning and retry budget | `Fully Implemented` | Limits restarts to $N$ per time window; exhausts cleanly. |
| **Phase 1: Dead-Name Port Recovery** | `Sources/OmniBridge/OmniBridge.c:705-733` | `OmniBridge_RecoverMachPort` | `Fully Implemented` | Deallocates dead names and clears stale port rights. |
| **Phase 1: Exponential Backoff** | `Sources/OmniCore/WatchdogSupervisor.swift:333-352` | Immediate `spawnDaemon()` | `Missing / Unimplemented` | Restarts immediately without delay or exponential backoff calculation. |

---

## 5. Critical Code Gaps & Actionable Recommendations

### Gap 1: Mach Dummy Demuxer Disconnection from OmniCore Window Tiling
- **Problem**: PLAN.md claims that MIG messages `96507`/`96508` trigger OmniBlack tiling minimization and `96509` restores tiled windows. In reality, `OmniBridge_DockMachDemux` simply returns a generic 36-byte `KERN_SUCCESS` response without invoking any Swift callback.
- **Recommended Fix**:
  1. Define a C callback type in `OmniBridge.h`:
     ```c
     typedef void (*OmniDockMinimizeHandler)(uint32_t wid, bool isMany);
     typedef void (*OmniDockRestoreHandler)(uint32_t wid, int32_t order, uint32_t relWid);
     void OmniBridge_SetDockActionCallbacks(OmniDockMinimizeHandler minHandler, OmniDockRestoreHandler restHandler);
     ```
  2. Implement specific cases in `OmniBridge_DockMachDemux` for `DOCK_MSG_MINIMIZE_WINDOW_WITH_TITLE` and `DOCK_MSG_RESTORE_WINDOW_WITH_ORDER` that unpack the `wid` and forward to the registered callbacks.
  3. Register Swift handlers in `MachDockServer` or `omniblackd` that invoke `DwindleTree.removeWindow(wid)` or `DwindleTree.insertWindow(wid)`.

### Gap 2: Silent Fallback in `bootstrap_check_in`
- **Problem**: `OmniBridge_StartDockMachServer` silently falls back to a private local port if `bootstrap_check_in` fails. The caller has no indication that Mach IPC registration failed.
- **Recommended Fix**:
  Provide an explicit error code or diagnostic flag indicating whether the port was checked into `bootstrap_port` or allocated locally, and log a warning in `omniblackd` when running in unentitled local fallback mode.

### Gap 3: Missing MIG Routine Logging
- **Problem**: `OmniBridge_DockMachDemux` contains no logging of received routine IDs.
- **Recommended Fix**:
  Add an `os_log` or optional callback invoked on every incoming message:
  ```c
  #include <os/log.h>
  static os_log_t s_dock_ipc_log = NULL;
  ...
  os_log_debug(s_dock_ipc_log, "Dock MIG Demux: received msg_id=%u", msg_id);
  ```

### Gap 4: Missing Exponential Backoff in Watchdog Supervisor
- **Problem**: When `omniblackd` crashes, the watchdog immediately respawns it in a tight loop until the budget is exhausted.
- **Recommended Fix**:
  Add an exponential backoff sleep in `WatchdogSupervisor.handleTermination`:
  ```swift
  let backoffSeconds = pow(2.0, Double(attempt - 1)) * 0.5 // 0.5s, 1.0s, 2.0s
  try? await Task.sleep(nanoseconds: UInt64(backoffSeconds * 1_000_000_000))
  ```

---
*Report compiled and certified by teamwork_preview_explorer_1.*
