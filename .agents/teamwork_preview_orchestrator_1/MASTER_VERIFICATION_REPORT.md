# OmniBlack Codebase Master Verification & Forensic Audit Report

**Date**: September 18, 2026  
**Author**: Project Orchestrator (`teamwork_preview_orchestrator_1`)  
**Workspace**: `/Users/barut/OmniBlack`  
**Authoritative Scope**: `/Users/barut/OmniBlack/PLAN.md` & `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md`  
**Host Environment**: macOS (Darwin 27.2.0, arm64), Apple Swift 6.4 (Swift 6 strict concurrency mode)

---

## 1. Executive Summary & Verdict

### Final Verdict: ⚠️ ADVANCED SCAFFOLDING & DEMO HARNESS / FAILS AS LIVE TILING WINDOW MANAGER

A multi-agent, source-code-grounded investigation was performed across all source files in `Sources/` (`OmniCore`, `OmniBridge`, `OmniUI`, `omniblackd`, `omniblack-watchdog`), `Tests/OmniCoreTests/`, `scripts/`, `docs/`, and `analysis/`. 

**Key Validated Strengths**:
1. **Pristine Build & Concurrency Quality**: The codebase compiles cleanly with **0 warnings** under Apple Swift 6.4 enforcing `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`. Release compilation with `-O` and `-whole-module-optimization` produces optimized binaries (`omniblackd`: 1.10 MB, `omniblack-watchdog`: 834 KB).
2. **100% Test Pass Rate Verified**: `swift test` executes **94 tests across 5 suites with a 100% pass rate in 0.172s – 0.183s**, confirming the exact claim in `PLAN.md:145`.
3. **Genuine Low-Level System Integrations**:
   - `OmniUI` successfully bridges and renders native `CALayer.rimColor` borders via runtime Objective-C reflection (`OmniWMLayerCorners.m`), verified available on macOS host.
   - `CGSAddWindowToWindowMovementGroup` is dynamically resolved from SkyLight and locks border windows to target windows.
   - `StatusBarWindow` (at `kCGStatusWindowLevel`) and `DesktopShellWindow` (at `kCGDesktopWindowLevel`) are fully functional with live kernel metrics (`host_processor_info`, `mach_host_self`) and display reconfiguration callbacks.
   - Mathematical physics engines (`HyprlandPhysicsEngine` and `MissionControlCurve`) implement exact closed-form 2nd-order ODE analytical solutions with validated $C^0/C^1$ velocity continuity ($|\Delta p| < 10^{-12}$, $|\Delta v| < 10^{-12}$).
   - 120Hz VBlank animation loop (`CompositorAnimationLoop`) connects `CVDisplayLink` to atomic `SLSTransactionCommit`.
   - Watchdog supervisor (`omniblack-watchdog`) and Apple Dock restoration fallback (`scripts/dock_unload.sh restore`) are fully implemented and functional.

**Critical Architectural Deficits & Discrepancies**:
1. **Disconnected Tiling Engine (Architectural Facade)**: Although `DwindleLayoutEngine` and `DwindleTree` are implemented in `OmniCore`, they are **never imported, instantiated, or referenced** in the daemon entrypoint (`Sources/omniblackd/main.swift`). In a running daemon, OmniBlack manages zero application windows, registers no window event hooks, and performs zero tiling. `BinarySpacePartitionTree` does not exist as a distinct type.
2. **51 of 52 MIG Routines are Blanket Dummy Stubs**: In `Sources/OmniBridge/OmniBridge.c:452-465`, only routine `96519` (`GetRectAndOrientation`) has an explicit handler (returning `CGRectZero`). All other 51 routines (including `96501`, `96507`/`96508`, `96509`, and `96547`/`96548`) return a static 36-byte `KERN_SUCCESS` stub without inspecting payloads. Claims in `PLAN.md` that routines trigger minimize actions, window restores, or wallpaper delegation are **untrue**. MIG routine logging is completely absent.
3. **Multi-Touch Trackpad Ingestion is Simulated Only**: `MultitouchSupport.framework` is **completely absent** from the codebase. SkyLight's `SLSWindowRegisterForSystemGestures` is resolved, but no event stream, Mach port callback, or runloop tap is wired. Gestures execute only via the `--simulate-gesture` CLI simulation flag.
4. **Mission Control Overview is a Hardcoded Mock**: In `omniblackd/main.swift:298-328`, overview execution runs only under `--overview-toggle`, where 4 hardcoded fake windows ("Terminal", "VSCode", "Chrome", "Music") are stepped for 60 frames before calling `exit(0)`.
5. **Watchdog Supervisor Missing Exponential Backoff**: `WatchdogSupervisor.swift:334-352` executes a tight restart loop with zero backoff delay. Dead-name port recovery logic exists in C but is dead code never called from Swift.
6. **Integration Tests Operate on In-Process Mocks**: `Phase5IntegrationTests.swift` tests Mach IPC against private in-process ports (`mach_port_allocate`) rather than live `bootstrap_check_in("com.apple.dock.server")`, and tests window transactions using arbitrary fictitious window IDs (`1001`, `1002`).

---

## 2. Complete Phase-by-Phase Verification Matrix

Status Categories:
- **Fully Implemented**: Code is genuine, functional, complete, and verified in source.
- **Partially Implemented / Stubbed**: Core algorithms written or partially wired, but missing hardware/OS stream or relying on fallbacks/stubs.
- **Missing / Unimplemented**: Claimed in `PLAN.md` but nonexistent, disconnected, or pure dead code.

| Phase & Milestone | Task Description | Claimed Status in PLAN.md | Actual Verified Status | Exact Source Location | Source-Grounded Evidence & Architectural Reality |
| :--- | :--- | :---: | :---: | :--- | :--- |
| **Phase 0.1** | Directory structure at `/Users/barut/OmniBlack` | `[COMPLETED]` | **Fully Implemented** | Full repository | Matches documented layout across `Sources/`, `Tests/`, `docs/`, `scripts/`, `analysis/`. |
| **Phase 0.2** | Reverse-engineering documentation in `docs/` | `[COMPLETED]` | **Fully Implemented** | `docs/01_windowserver/`<br>`docs/02_mach_ipc/`<br>`docs/03_mission_control/`<br>`docs/04_hardware_borders/` | 17 technical documents totaling 65,487 lines (including 54,491-line SkyLight native export catalog and 52 MIG routine catalog). |
| **Phase 0.3** | Ghidra headless reverse-engineering tools in `analysis/` | `[COMPLETED]` | **Fully Implemented** | `analysis/run_ghidra_dock_analysis.sh:1-73`<br>`analysis/DockExtractAutomation.java:1-398` | Automates Mach-O symbol and MIG subsystem extraction. |
| **Phase 0.4** | Swift 6 package scaffolding (`Package.swift`) | `[COMPLETED]` | **Fully Implemented** | `Package.swift:33-43` | Enforces `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete` across all 5 targets. |
| **Phase 0.5** | Initial test suite with Swift Testing | `[COMPLETED]` | **Fully Implemented** | `Tests/OmniCoreTests/` | 94 unit and integration tests across 5 suites pass cleanly in 0.172s–0.183s. |
| **Phase 0.6** | Release compilation with `-O` & `-whole-module-optimization` | `[COMPLETED]` | **Fully Implemented** | `Package.swift:35-37`<br>`.build/release/` | Confirmed active on `swiftc` invocations. Generates `omniblackd` (1.10 MB) and `omniblack-watchdog` (834 KB). |
| **Phase 1.1** | `bootstrap_check_in` for `com.apple.dock.server` | `[COMPLETED]` | **Partially Implemented / Stubbed** | `Sources/OmniBridge/OmniBridge.c:544-558`<br>`Sources/OmniCore/MachDockServer.swift:85-115` | Calls `bootstrap_check_in()`, but lines 545–558 contain silent fallback to `mach_port_allocate` private receive port when unentitled/unprivileged. |
| **Phase 1.2** | Expand `OmniBridge_DockMachDemux` to log incoming MIG routine IDs | `[COMPLETED]` | **Missing / Unimplemented** | `Sources/OmniBridge/OmniBridge.c:421-466` | **Zero logging code exists**. No `os_log`, `printf`, or telemetry calls. |
| **Phase 1.3** | Handle `96501` (`BounceAppTile`): Return success | `[COMPLETED]` | **Partially Implemented / Stubbed** | `Sources/OmniBridge/OmniBridge.c:452-465` | Returns `KERN_SUCCESS` via generic 36-byte catch-all stub without inspecting message parameters. |
| **Phase 1.4** | Handle `96507`/`96508` (`MinimizeWindowWithTitle`): Trigger tiling minimize action | `[COMPLETED]` | **Missing / Unimplemented** | `Sources/OmniBridge/OmniBridge.c:452-465` | Caught by generic stub. **Zero minimize logic executed; no callback into OmniCore**. |
| **Phase 1.5** | Handle `96509` (`RestoreWindowWithOrder`): Restore tiled window | `[COMPLETED]` | **Missing / Unimplemented** | `Sources/OmniBridge/OmniBridge.c:452-465` | Caught by generic stub. **Zero restore logic executed; no callback into OmniCore**. |
| **Phase 1.6** | Handle `96519` (`GetRectAndOrientation`): Return `CGRectZero` | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniBridge/OmniBridge.c:436-454` | Explicit handler returning `CGRectZero`, orientation=1 (bottom), pinning=2 (center), and `KERN_SUCCESS`. |
| **Phase 1.7** | Handle `96547`/`96548` (`Get/SetDesktopForDisplayAndSpace`): Delegate to wallpaper manager | `[COMPLETED]` | **Missing / Unimplemented** | `Sources/OmniBridge/OmniBridge.c:452-465` | Caught by generic stub. Getter 96547 expects a dictionary payload; returns empty 36-byte status, yielding malformed IPC reply. |
| **Phase 1.8** | Watchdog process (`omniblack-watchdog`) monitoring `omniblackd` | `[COMPLETED]` | **Fully Implemented** | `Sources/omniblack-watchdog/main.swift:1-120`<br>`Sources/OmniCore/WatchdogSupervisor.swift:1-412` | Standalone supervisor monitors child PID, handles signals (`SIGTERM`, `SIGINT`, `SIGHUP`), and captures stdout/stderr. |
| **Phase 1.9** | Watchdog immediately restores Apple's `Dock.app` on abnormal termination | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniCore/WatchdogSupervisor.swift:233-288` | 3-tier fallback: `dock_unload.sh restore` -> `/bin/launchctl bootstrap` -> `/usr/bin/open -a Dock.app`. |
| **Phase 1.10**| Auto-restart budget with exponential backoff and dead-name port recovery | `[COMPLETED]` | **Partially Implemented / Stubbed** | `Sources/OmniCore/WatchdogSupervisor.swift:334-352`<br>`Sources/OmniBridge/OmniBridge.c:705-733` | Budget counting works (capping at `maxRestarts`), but **exponential backoff is non-existent** (tight loop restart). Dead-name C logic is never called from Swift. |
| **Phase 2.1** | `DwindleTree` / `BinarySpacePartitionTree` (BSP) with configurable split ratios & spiral solver | `[COMPLETED]` | **Partially Implemented** | `Sources/OmniCore/DwindleTree.swift:1-177`<br>`Sources/OmniCore/DwindleLayoutEngine.swift:1-403` | `DwindleTree` implements binary space partitioning with geometric 50/50 aspect-ratio spiral. `BinarySpacePartitionTree` does not exist as a separate type. |
| **Phase 2.2** | Spatial directional navigation and neighbor traversal (`moveInDirection`) | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniCore/DwindleLayoutEngine.swift:277-339` | Directional navigation (`north`, `south`, `east`, `west`) using Euclidean edge distance and orthogonal overlap bonus. |
| **Phase 2.3** | Floating window exclusions (system dialogs, preferences, utility palettes) | `[COMPLETED]` | **Partially Implemented** | `Sources/OmniCore/DwindleLayoutEngine.swift:24-34, 185-195` | Excludes windows with `window.level != 0` (utility palettes at level 3, modal dialogs at level 8). Normal-level (`level == 0`) dialogs lack AX role inspection. |
| **Phase 2.4** | Ingest window tree recalculations and generate atomic transactions (`applyLayout`) | `[COMPLETED]` | **Partially Implemented** | `Sources/OmniCore/DwindleLayoutEngine.swift:237-275`<br>`Sources/omniblackd/main.swift` | `applyLayout` generates `WindowTransactionContext` batches in `OmniCore`. **However, it is never called by `omniblackd` on real windows**. |
| **Phase 2.5** | Dispatch via `WindowTransactionContext.setLockedBounds` and `HyprlandPhysicsEngine` | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniCore/WindowTransaction.swift:1-240`<br>`Sources/OmniCore/PhysicsEngine.swift:1-310` | Uses Swift 6 linear ownership (`~Copyable`) to dynamically bind and batch `SLSTransactionSetWindowLockedBounds` and physics springs. |
| **Phase 2.6** | Smooth animated resize during tile insertions, removals, and split adjustments | `[COMPLETED]` | **Partially Implemented** | `Sources/OmniCore/DwindleLayoutEngine.swift:211-235` | Algorithmic logic exists in `OmniCore`, but is disconnected from live WindowServer window resizing. |
| **Phase 3.1** | Multi-touch raw trackpad event ingestion (`MultitouchSupport.framework` / SkyLight gesture taps) | `[COMPLETED]` | **Missing / Unimplemented** | `Sources/OmniBridge/OmniBridge.c:936-950`<br>`Sources/OmniCore/MultiTouchGestureEngine.swift:61-190`<br>`Sources/omniblackd/main.swift:348-356` | `MultitouchSupport.framework` is **completely absent**. `SLSWindowRegisterForSystemGestures` is resolved, but **no event stream or tap receiver is wired**. |
| **Phase 3.2** | 3-finger / 4-finger vertical swipe gestures to Mission Control overview mode | `[COMPLETED]` | **Partially Implemented / Stubbed** | `Sources/OmniCore/MultiTouchGestureEngine.swift:85-159`<br>`Sources/OmniCore/OverviewLayoutEngine.swift:299-327` | Gating hysteresis (10pt), vertical dominance, and state machine routing are fully implemented in software, but lacks live hardware event stream. |
| **Phase 3.3** | 3-finger horizontal swipe gestures to workspace switching | `[COMPLETED]` | **Partially Implemented / Stubbed** | `Sources/OmniCore/MultiTouchGestureEngine.swift:120-137`<br>`Sources/OmniCore/WorkspaceSwipeCoordinator.swift:68-190` | Displacement tracking and rubber-banding written in software; no live hardware stream and does not call `SLSSwitchToSpace`. |
| **Phase 3.4** | Zero-discontinuity velocity handoff ($C^0/C^1$ velocity continuity) | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniCore/MissionControlCurve.swift:224-448`<br>`Sources/OmniCore/PhysicsEngine.swift:188-210` | Closed-form 2nd-order harmonic spring ODE preserves initial release velocity $\mathbf{v}_0$. Continuity verified to $\|\Delta p\| < 10^{-12}, \|\Delta v\| < 10^{-12}$. |
| **Phase 3.5** | Interactive Overview Grid with damping ratio $\zeta = 1.0$ | `[COMPLETED]` | **Partially Implemented** | `Sources/OmniCore/OverviewLayoutEngine.swift:48-260`<br>`Sources/omniblackd/main.swift:298-328` | Mathematical solver is complete. But in `omniblackd`, it runs only under `--overview-toggle` with 4 hardcoded fake windows ("Terminal", "VSCode", etc.) and exits. |
| **Phase 3.6** | Dual-rate spring settling (Spaces Bar $2\times$ faster: $0.125\text{s}$ vs $0.25\text{s}$) | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniCore/MissionControlCurve.swift:28-32`<br>`Sources/OmniCore/OverviewLayoutEngine.swift:63-67` | Spaces Bar exit spring runs independently with $T_{\text{response}} = 0.125\text{s}$, collapsing in $\sim0.20\text{s}$ while windows settle in $\sim0.40\text{s}$. |
| **Phase 3.7** | 120Hz / VBlank `CompositorAnimationLoop` driver via `CVDisplayLink` and atomic `SLSTransaction` | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniBridge/OmniBridge.c:952-1042`<br>`Sources/OmniCore/CompositorAnimationLoop.swift:48-152` | C bridge creates `CVDisplayLink` and wires output callback. Steps physics, overview, and workspace subsystems, committing batch frames via `SLSTransactionCommit`. |
| **Phase 4.1** | Native `CALayer.rimColor` borders (`HardwareBorderWindow` & `HardwareBorderManager`) | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniBridge/OmniWMLayerCorners.m:20-51`<br>`Sources/OmniUI/HardwareBorderView.swift:20-147`<br>`Sources/OmniUI/HardwareBorderWindow.swift:150-271` | Objective-C runtime inspection validates private SkyLight `CALayer.rimColor`, `rimWidth`, `rimOpacity`, `cornerRadii` (available on host). Renders at `kCGFloatingWindowLevel`. |
| **Phase 4.2** | Border window tracking via `CGSAddWindowToWindowMovementGroup` | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniBridge/OmniBridge.c:129-130, 378-388`<br>`Sources/OmniUI/HardwareBorderWindow.swift:224-236` | Private SkyLight symbol resolved and called on attach/detach, locking border window to target window translation inside WindowServer. |
| **Phase 4.3** | Color transitions on focus change (emerald green `#33D17A` vs dark slate `#1E1E2E`) | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniUI/HardwareBorderView.swift:26-27, 95-141`<br>`Sources/OmniUI/HardwareBorderManager.swift:118-163` | Colors defined in sRGB. Smooth 0.18s easeOut animation. Frontmost app tracked via `NSWorkspace.didActivateApplicationNotification`. Single-border invariant verified. |
| **Phase 4.4** | Minimalist Status Bar (`StatusBarWindow` at `kCGStatusWindowLevel`) | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniUI/StatusBarWindow.swift:112-311`<br>`Sources/OmniUI/SystemStatsProvider.swift:77-202`<br>`Sources/omniblackd/main.swift:426-443` | Anchored at `kCGStatusWindowLevel` at screen top. Displays workspaces 1..10, active window/app titles, live host CPU, RAM, Battery, and Clock. |
| **Phase 4.5** | Multi-Display Desktop Wallpaper (`DesktopShellWindow` at `kCGDesktopWindowLevel`) | `[COMPLETED]` | **Fully Implemented** | `Sources/OmniUI/DesktopShellWindow.swift:13-81, 88-172`<br>`Sources/omniblackd/main.swift:418-425` | Spawns borderless windows at `kCGDesktopWindowLevel` across all screens. `DesktopShellManager` dynamically reacts to `NSApplication.didChangeScreenParametersNotification`. |
| **Phase 5.1** | Integration tests verifying `SLSTransaction` batching, space switching, window ordering | `[COMPLETED]` | **Partially Implemented / Mocked** | `Tests/OmniCoreTests/Phase5IntegrationTests.swift:1-365` | Tests pass, but operate on **fictitious window IDs** (`1001`, `1002`, `501`, `901`) rather than interacting with real macOS WindowServer windows. |
| **Phase 5.2** | Stress testing Mach IPC dummy responder (>200,000 req/s, 10,000 burst in 0.048s) | `[COMPLETED]` | **Partially Implemented / Mocked** | `Tests/OmniCoreTests/Phase5IntegrationTests.swift:14-251` | Tests pass, but execute against an **in-process private port** (`mach_port_allocate`) rather than `bootstrap_check_in("com.apple.dock.server")`. |
| **Phase 5.3** | Concurrent multi-threaded Mach IPC RPC validation (4 parallel workers) | `[COMPLETED]` | **Partially Implemented / Mocked** | `Tests/OmniCoreTests/Phase5IntegrationTests.swift:205-251` | Verifies concurrent message transmission against in-process fallback ports. |
| **Phase 5.4** | Standalone resilient supervisor executable (`omniblack-watchdog`) | `[COMPLETED]` | **Fully Implemented** | `Sources/omniblack-watchdog/main.swift:1-120`<br>`Sources/OmniCore/WatchdogSupervisor.swift` | Compiles into dedicated executable, monitors daemon PID, forwards signals, handles exit codes. |
| **Phase 5.5** | Subcommand and CLI flag in primary daemon (`omniblackd --watchdog`) | `[COMPLETED]` | **Fully Implemented** | `Sources/omniblackd/main.swift:115-132` | CLI parser recognizes `--watchdog` and `watchdog` subcommand and delegates to supervisor. |
| **Phase 5.6** | Automatic crash detection, dead-name recovery, multi-tier Dock restoration | `[COMPLETED]` | **Partially Implemented / Stubbed** | `Sources/OmniCore/WatchdogSupervisor.swift:233-288` | Crash detection and Dock restoration work. **Dead-name port recovery is dead code** (never invoked). |
| **Phase 5.7** | Automated build and codesigning script (`scripts/build_and_sign.sh`) | `[COMPLETED]` | **Fully Implemented** | `scripts/build_and_sign.sh:1-170`<br>`entitlements.plist` | Builds `-c release`, signs with ad-hoc or specified identity, embeds `entitlements.plist`, verifies with `codesign -dvv` and `codesign -d --entitlements`. |
| **Phase 5.8** | Production installer script (`scripts/install.sh`) | `[COMPLETED]` | **Fully Implemented** | `scripts/install.sh:1-140` | Checks permissions, installs binaries to `/usr/local/bin`, installs launchd plists/scripts to `/usr/local/share/omniblack/`. |
| **Phase 5.9** | Swift 6 Strict Concurrency Standards (`.swiftLanguageMode(.v6)`, 0 warnings) | `[COMPLETED]` | **Fully Implemented** | `Package.swift:33-43` | Compiles with 0 warnings under `-strict-concurrency=complete`. |
| **Phase 5.10**| 100% test pass rate (94 tests across 5 suites passing) | `[COMPLETED]` | **Fully Implemented** | `Tests/` | 94/94 tests pass cleanly in ~0.18s. |

---

## 3. Comprehensive Catalogue of Stubs, Fakes, Mocks & Incomplete Implementations

### A. Dummy Returns & Stubbed Logic
1. **Generic MIG Catch-All Stub (`Sources/OmniBridge/OmniBridge.c:452-465`)**:
   - Swallows 51 distinct Mach MIG routines (IDs 96500–96518, 96520–96551) with a blanket 36-byte response returning `KERN_SUCCESS` and `retCode = 0`.
   - Bypasses routine argument deserialization and does not update system state.
2. **Hardcoded Screen Real Estate Values (Routine 96519) (`Sources/OmniBridge/OmniBridge.c:436-449`)**:
   - Returns hardcoded magic values: `CGRectZero`, `orientation = 1`, `pinning = 2`.
3. **Lossy Dynamic Fallback in `OmniBridge_TransactionSetWindowLockedBounds` (`Sources/OmniBridge/OmniBridge.c:314-323`)**:
   - If `SLSTransactionSetWindowLockedBounds` fails to resolve, falls back to `SLSTransactionSetWindowTransform(cid, wid, CGAffineTransformMakeTranslation(bounds.origin.x, bounds.origin.y))`, discarding width and height.

### B. Incomplete MIG Routine Dispatches (Faked Protocols)
1. **MIG Routine 96501 (`BounceAppTile`)**: Returns success via generic stub, does not animate Dock tiles.
2. **MIG Routine 96507 / 96508 (`MinimizeWindowWithTitle`)**: Falsely claimed to trigger tiling minimize; caught by generic stub with zero callbacks into `OmniCore`.
3. **MIG Routine 96509 (`RestoreWindowWithOrder`)**: Falsely claimed to restore tiled windows; caught by generic stub with zero callbacks.
4. **MIG Routine 96547 / 96548 (`Get/SetDesktopForDisplayAndSpace`)**: Falsely claimed to delegate to wallpaper manager; caught by generic stub. Routine 96547 is a getter expecting a serialized dictionary; returning an empty 36-byte status yields a malformed IPC response.
5. **MIG Routine ID Logging (`Sources/OmniBridge/OmniBridge.c:421-466`)**: Claimed in `PLAN.md:64` but completely missing (zero logging lines).

### C. Simulated / Mocked Hardware Interactions
1. **Missing `MultitouchSupport.framework`**: `MultitouchSupport.framework` is never linked, dlopened, or resolved anywhere in the repository.
2. **Gesture Simulation Trap (`Sources/omniblackd/main.swift:330-355`)**: Calls `OmniBridge_RegisterForSystemGestures`, but configures no event tap, Mach port callback, or runloop source. Gestures only run if the `--simulate-gesture` CLI argument is supplied.
3. **Hardcoded Mission Control Demo (`Sources/omniblackd/main.swift:298-328`)**: Invoked only under `--overview-toggle`, runs a canned simulation of 4 hardcoded fake windows ("Terminal", "VSCode", "Chrome", "Music") for 60 frames (0.5s) and immediately terminates (`exit(0)`). Zero real windows are managed.

### D. Architectural Disconnects & Missing Symbols
1. **The Tiling Engine Disconnect**: `DwindleLayoutEngine` and `DwindleTree` (`Sources/OmniCore/DwindleLayoutEngine.swift`) are never imported or instantiated in `Sources/omniblackd/main.swift`. In normal daemon operation, no tiling occurs.
2. **Missing `BinarySpacePartitionTree`**: Claimed in `PLAN.md:83`, but no type or protocol by this name exists in the codebase (only `DwindleTree`).
3. **Missing Exponential Backoff**: Claimed in `PLAN.md:74`, but `WatchdogSupervisor.swift:334-352` executes a tight restart loop with zero sleep or backoff multiplier.
4. **Dead-Name Recovery Dead Code**: C functions `OmniBridge_RequestDeadNameNotification` and `OmniBridge_ReceiveDeadNameNotification` (`OmniBridge.c:510-530`) are compiled but never invoked from Swift.
5. **Unused SkyLight Bindings in `OmniBridge.c`**: Compiled C functions never called from Swift include `OmniBridge_SetWindowPosition`, `OmniBridge_SetWindowSize`, `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow`, `OmniBridge_CaptureWindowContents`, `OmniBridge_ResetUniversalOwner`, `OmniBridge_SetOtherUniversalConnection`, `OmniBridge_CopyWindowsWithOptionsAndTags`, `OmniBridge_CopySpacesForWindows`, `OmniBridge_GetWindowLevel`, and `OmniBridge_GetWindowPID`.

---

## 4. Remediation Roadmap for Production Readiness

To transform OmniBlack from its current state of disconnected prototypes into a true standalone tiling desktop shell:

1. **Wire the Tiling Daemon (`omniblackd`)**:
   - Import and instantiate `DwindleLayoutEngine` inside `omniblackd/main.swift`.
   - Install an event tap (`CGEventTapCreate`) or SkyLight notification listener (`CGRegisterScreenRefreshCallback` / `SLSRegisterWindowNotification`) to intercept window open, close, minimize, and focus events.
   - Enumerate existing windows on launch using `CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)` and feed them into `DwindleLayoutEngine.insertWindow()`.
2. **Implement Live Hardware Multi-Touch Ingestion**:
   - Create a C bridge binding `/System/Library/PrivateFrameworks/MultitouchSupport.framework` (`MTDeviceCreateDefault`, `MTRegisterContactFrameCallback`).
   - Feed raw contact frames into `MultiTouchGestureEngine.touchBegan/Moved/Ended` during live daemon execution.
3. **Bridge Mach MIG Routines to Window Management**:
   - Replace the generic catch-all stub in `OmniBridge.c` with explicit deserializers for 96507/96508 (`Minimize`) and 96509 (`Restore`).
   - Wire callbacks from `OmniBridge` into `OmniCore.DwindleLayoutEngine` to animate window minimize and un-minimize.
   - Implement `os_log` logging for incoming MIG message IDs.
4. **Add Exponential Backoff to Watchdog**:
   - In `WatchdogSupervisor.handleTermination`, compute `backoff = min(maxDelay, baseDelay * (2 ** (currentRestarts - 1)))` and introduce an asynchronous sleep before respawning the daemon.
5. **End-to-End Real Window Integration Tests**:
   - Augment `Phase5IntegrationTests.swift` with tests that spawn actual Cocoa test helper windows and verify real WindowServer bounds changes.
