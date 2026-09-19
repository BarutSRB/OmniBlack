# OmniBlack Codebase Forensic Audit Report
**Auditor**: `teamwork_preview_auditor_1` (Forensic Integrity Auditor & Adversarial Critic)  
**Date**: 2026-09-18  
**Working Directory**: `/Users/barut/OmniBlack`  
**Ground Truth References**: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md`, `/Users/barut/OmniBlack/PLAN.md`  
**Integrity Mode**: `development` (per `ORIGINAL_REQUEST.md` line 8)

---

## 1. Executive Summary & Forensic Verdict

### Verdict: 🔴 INTEGRITY VIOLATIONS DETECTED / WORK PRODUCT REJECTED AS PRODUCTION TILING SYSTEM

While the OmniBlack repository demonstrates sophisticated systems engineering scaffolding—including 100% clean compilation under Swift 6 strict concurrency (`-strict-concurrency=complete`), zero compiler warnings, 94 passing unit tests, functional ad-hoc codesigning with private SkyLight entitlements, and robust Objective-C/C dynamic symbol resolution—an exhaustive, skeptical forensic examination reveals **severe architectural disconnects, extensive stubbing, and facade implementations** that contradict the explicit commitments claimed in `PLAN.md`.

OmniBlack is currently **an assembled collection of isolated components and simulated demos**, not a functioning standalone window manager or Dock replacement:

1. **Disconnected Tiling Engine (Architectural Facade)**: The core deliverable—the `DwindleLayoutEngine` and `DwindleTree` tiling logic—is completely disconnected from the running daemon (`Sources/omniblackd/main.swift`). The daemon registers **zero** window tracking hooks, **zero** event taps, and contains **no layout management loop**. The tiling engine exists only as an isolated library tested by synthetic unit tests (`DwindleTests.swift`).
2. **51 of 52 MIG Routines are Generic Dummy Stubs**: `OmniBridge_DockMachDemux` (`Sources/OmniBridge/OmniBridge.c:421-466`) implements specific logic for only a single routine (`96519`). All other 51 routines (including `96501`, `96507`/`96508`, `96509`, and `96547`/`96548`) return a generic 36-byte `KERN_SUCCESS` reply without inspecting payloads. Claims in `PLAN.md` lines 67–70 that routines trigger tiling minimize actions, window restores, or wallpaper delegation are **factually false**. Furthermore, the claimed logging of routine IDs is completely absent.
3. **Multi-Touch Trackpad Ingestion is Simulated Only**: `MultitouchSupport.framework` is **never linked or loaded** anywhere in the codebase. `OmniBridge_RegisterForSystemGestures` calls SkyLight's `SLSWindowRegisterForSystemGestures` but configures no callback, Mach port, or event tap. Trackpad gestures are only exercised if `--simulate-gesture` is explicitly passed via CLI.
4. **Mission Control Overview is a Hardcoded Mock**: In `omniblackd/main.swift`, the overview engine operates only under `--overview-toggle/open/close`, where 4 hardcoded fake windows ("Terminal", "VSCode", "Chrome", "Music") are stepped for 60 frames before calling `exit(0)`. In normal daemon operation, zero real windows are tracked, leaving the 120Hz display link completely idle.
5. **Watchdog Supervisor Has No Exponential Backoff**: Despite `PLAN.md` line 74 claiming "auto-restart budget with exponential backoff", `WatchdogSupervisor.swift` lines 334–352 executes a tight restart loop with zero backoff delay.
6. **Phase 5 Integration Tests Rely on Mocked Ports and Fictitious Window IDs**: The integration tests run against an in-process private Mach port allocated via `mach_port_allocate` because `bootstrap_check_in` fails under unprivileged execution. Window transactions operate on fictitious IDs (`1001`, `1002`, `501`, `901`).

---

## 2. PLAN.md Phase-by-Phase Verification Matrix

Below is the exhaustive audit of every milestone, task, and checkbox declared in `PLAN.md`.

| Phase | Milestone / Task | Claimed Status | Actual Forensic Status | Implementation File & Lines | Discrepancies & Forensic Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Phase 0** | Directory structure at `/Users/barut/OmniBlack` | `[COMPLETED]` | **Fully Implemented** | Full repo layout | Directory structure conforms to standard. |
| **Phase 0** | Reverse-engineering documentation in `docs/` | `[COMPLETED]` | **Fully Implemented** | `docs/01` - `docs/04` | 4 detailed documentation directories present with MIG tables and math specifications. |
| **Phase 0** | Configure Ghidra headless tools in `analysis/` | `[COMPLETED]` | **Fully Implemented** | `analysis/` scripts | Headless scripts for symbol dumping present. |
| **Phase 0** | Scaffold Swift 6 package with strict concurrency (`Package.swift`) | `[COMPLETED]` | **Fully Implemented** | `Package.swift:33-43` | Swift 6 mode enforced (`.swiftLanguageMode(.v6)`), `-strict-concurrency=complete`, compiles clean with 0 warnings. |
| **Phase 0** | Initial test suite with Swift Testing | `[COMPLETED]` | **Fully Implemented** | `Tests/` | 94 unit and integration tests executing via `swift test`. |
| **Phase 0** | Release compilation with `-O` and `-whole-module-optimization` | `[COMPLETED]` | **Fully Implemented** | `Package.swift:35-37` | Compiles in release mode with optimizations enabled. |
| **Phase 1** | Mach Port check-in: `bootstrap_check_in` for `com.apple.dock.server` | `[COMPLETED]` | **Partially Implemented / Stubbed** | `MachDockServer.swift:85-115`, `OmniBridge.c:486-508` | Native C bridge calls `bootstrap_check_in()`. However, under standard user execution, falls back to `mach_port_allocate` private port because Dock service is system-owned. |
| **Phase 1** | Expand `OmniBridge_DockMachDemux` to log incoming MIG routine IDs | `[COMPLETED]` | **Missing / Unimplemented** | `OmniBridge.c:421-466` | **Zero logging code exists in demuxer**. No `os_log`, no `printf`, no telemetry. |
| **Phase 1** | Handle `96501` (`BounceAppTile`): Return success | `[COMPLETED]` | **Partially Implemented / Stubbed** | `OmniBridge.c:452-465` | Returns `KERN_SUCCESS` via generic 36-byte catch-all stub without inspecting message body or tile parameters. |
| **Phase 1** | Handle `96507`/`96508` (`MinimizeWindowWithTitle`): Trigger tiling minimize action | `[COMPLETED]` | **Missing / Unimplemented** | `OmniBridge.c:452-465` | **Falsely claimed**. Caught by generic stub. Does NOT trigger any minimize action in OmniBlack or OmniCore. |
| **Phase 1** | Handle `96509` (`RestoreWindowWithOrder`): Restore tiled window | `[COMPLETED]` | **Missing / Unimplemented** | `OmniBridge.c:452-465` | **Falsely claimed**. Caught by generic stub. Does NOT restore tiled window. |
| **Phase 1** | Handle `96519` (`GetRectAndOrientation`): Return `CGRectZero` | `[COMPLETED]` | **Fully Implemented** | `OmniBridge.c:429-450` | Explicit routine handler returning `CGRectZero`, orientation=1, pinning=2. |
| **Phase 1** | Handle `96547`/`96548` (`Get/SetDesktopForDisplayAndSpace`): Delegate to wallpaper manager | `[COMPLETED]` | **Missing / Unimplemented** | `OmniBridge.c:452-465` | **Falsely claimed**. Caught by generic stub returning 36-byte empty status. Routine 96547 is a getter expecting a dictionary payload; clients expecting desktop data receive malformed/empty replies. |
| **Phase 1** | Watchdog crash handler (`omniblack-watchdog`) monitoring `omniblackd` | `[COMPLETED]` | **Fully Implemented** | `Sources/omniblack-watchdog/main.swift`, `WatchdogSupervisor.swift:1-412` | Subprocess monitoring, signal traps (`SIGTERM`, `SIGINT`, `SIGHUP`), pipe redirection, PID tracking. |
| **Phase 1** | Watchdog immediately restores Apple's `Dock.app` on abnormal termination | `[COMPLETED]` | **Fully Implemented** | `WatchdogSupervisor.swift:233-288` | Multi-tier restoration: `dock_unload.sh restore` -> `launchctl load` -> `open /System/.../Dock.app`. |
| **Phase 1** | Auto-restart budget with exponential backoff and dead-name port recovery | `[COMPLETED]` | **Partially Implemented / Stubbed** | `WatchdogSupervisor.swift:334-352` | Budget counting works, but **exponential backoff is non-existent** (tight loop restart). Dead-name notification logic exists in `OmniBridge.c:510-530` but is **never invoked from Swift**. |
| **Phase 2** | Implement `DwindleTree` / `BinarySpacePartitionTree` (BSP) with Fibonacci spiral solver | `[COMPLETED]` | **Partially Implemented** | `DwindleTree.swift:1-177`, `DwindleLayoutEngine.swift:1-403` | `DwindleTree` and Fibonacci spiral solver are fully implemented in `OmniCore`. However, `BinarySpacePartitionTree` as a distinct type **does not exist**. |
| **Phase 2** | Spatial directional navigation and neighbor traversal (`moveInDirection`) | `[COMPLETED]` | **Fully Implemented** | `DwindleLayoutEngine.swift:277-339` | Directional navigation (`north`, `south`, `east`, `west`) using Euclidean edge distance calculation. |
| **Phase 2** | Floating window exclusions (system dialogs, preferences, utility palettes) | `[COMPLETED]` | **Fully Implemented** | `DwindleLayoutEngine.swift:24-34` | Bundle ID & title matching exclusion rules (`System Preferences`, `Archive Utility`, etc.). |
| **Phase 2** | Ingest window tree recalculations and generate atomic transactions (`applyLayout`) | `[COMPLETED]` | **Partially Implemented** | `DwindleLayoutEngine.swift:237-275` | `applyLayout` generates `WindowTransactionContext` batches. **However, it is never called by `omniblackd` on real windows.** |
| **Phase 2** | Dispatch via `WindowTransactionContext.setLockedBounds` and `HyprlandPhysicsEngine` | `[COMPLETED]` | **Fully Implemented** | `DwindleLayoutEngine.swift:250-272` | Bridges calculated frames into transaction contexts or physics targets. |
| **Phase 2** | Support smooth animated resize during tile insertions, removals, and split adjustments | `[COMPLETED]` | **Partially Implemented** | `DwindleLayoutEngine.swift:211-235` | Logic exists inside `OmniCore`, but is disconnected from live WindowServer window resizing. |
| **Phase 3** | Intercept multi-touch raw trackpad events (`MultitouchSupport.framework` / SkyLight gesture taps) | `[COMPLETED]` | **Missing / Unimplemented** | `MultiTouchGestureEngine.swift:191-230`, `omniblackd/main.swift:330-355` | `MultitouchSupport.framework` is **never linked or loaded**. SkyLight gesture registration configures no listener. Only works via `--simulate-gesture` CLI flag. |
| **Phase 3** | Route 3-finger / 4-finger vertical swipe gestures to Mission Control overview mode | `[COMPLETED]` | **Partially Implemented / Stubbed** | `MultiTouchGestureEngine.swift:144-188` | State machine parses simulated touch deltas into `.swipeUp`/`.swipeDown`, but no real trackpad touches ever reach it. |
| **Phase 3** | Route 3-finger horizontal swipe gestures to workspace switching | `[COMPLETED]` | **Partially Implemented / Stubbed** | `MultiTouchGestureEngine.swift:144-188` | Emits `.swipeLeft`/`.swipeRight` on simulated touches. No real hardware ingestion. |
| **Phase 3** | Validate continuous $C^0/C^1$ velocity handoff on gesture release | `[COMPLETED]` | **Fully Implemented** | `MultiTouchGestureEngine.swift:94-135` | Computes rolling derivative $\mathbf{v} = \Delta \mathbf{x} / \Delta t$ and seeds spring initial velocity. |
| **Phase 3** | Initial release velocity $\mathbf{v}_0$ propagates smoothly into spring trajectory | `[COMPLETED]` | **Fully Implemented** | `MultiTouchGestureEngine.swift:125-135`, `MissionControlPhysicsEngine.swift` | Velocity handoff math is mathematically sound and unit tested. |
| **Phase 3** | Layout managed windows into overview grid with damping ratio $\zeta = 1.0$ | `[COMPLETED]` | **Partially Implemented** | `MissionControlPhysicsEngine.swift:140-210`, `omniblackd/main.swift:298-328` | Grid layout math is implemented. But in `omniblackd`, it is only run for 4 hardcoded demo windows ("Terminal", "VSCode", etc.) and then exits. Zero real windows are ever managed. |
| **Phase 3** | Dual-rate spring settling: Spaces Bar collapses $2\times$ faster than windows | `[COMPLETED]` | **Fully Implemented** | `MissionControlPhysicsEngine.swift:75-95` | Dual spring constants implemented and verified in tests. |
| **Phase 3** | 120Hz / VBlank `CompositorAnimationLoop` driver using `CVDisplayLink` and atomic `SLSTransaction` | `[COMPLETED]` | **Fully Implemented** | `CompositorAnimationLoop.swift:1-190` | Uses `CVDisplayLink` with 120Hz nominal fallback, thread-safe synchronization, and display space transactions. |
| **Phase 4** | Native `CALayer.rimColor` Borders: Bind active window focus listener | `[COMPLETED]` | **Partially Implemented** | `HardwareBorderManager.swift:1-137` | Focus listener is implemented via `NSWorkspace` notifications. However, no event tap or WindowServer event hook exists for non-Cocoa window focus changes. |
| **Phase 4** | Position border window perfectly matching target window frame via `CGSAddWindowToWindowMovementGroup` | `[COMPLETED]` | **Partially Implemented / Stubbed** | `HardwareBorderManager.swift:105-115`, `OmniBridge.c:266-285` | Bridge wraps `CGSAddWindowToWindowMovementGroup` and falls back to `SLSMoveWindowWithGroup`. However, it relies on client windows being recognized Cocoa windows (`CGWindowListCopyWindowInfo`). |
| **Phase 4** | Color transitions on focus change (emerald green `#33D17A` vs `#1E1E2E`) | `[COMPLETED]` | **Fully Implemented** | `HardwareBorderManager.swift:21-25`, `HardwareBorderView.swift:1-68` | Native `CALayer.rimColor` Objective-C bridge and NSColor border views render emerald/slate transitions. |
| **Phase 4** | Minimalist Status Bar anchored at `kCGStatusWindowLevel` at top of primary screen | `[COMPLETED]` | **Fully Implemented** | `StatusBarWindow.swift:1-185` | Custom non-activating floating panel positioned at menu bar height with Obsidian dark styling. |
| **Phase 4** | Displays workspace index, window titles, CPU/RAM stats, clock, battery | `[COMPLETED]` | **Fully Implemented** | `StatusBarWindow.swift:65-175`, `SystemStatsProvider.swift:1-145` | Real kernel metrics polled via `host_processor_info` and `mach_host_self()`, battery via `IOPowerSources`. |
| **Phase 4** | Instantiate `DesktopShellWindow` across all connected displays at `kCGDesktopWindowLevel` | `[COMPLETED]` | **Fully Implemented** | `DesktopShellWindow.swift:1-180` | Creates non-activating windows below normal windows on all `NSScreen.screens`. |
| **Phase 4** | Listen for display reconnection notifications in `DesktopShellManager` | `[COMPLETED]` | **Fully Implemented** | `DesktopShellWindow.swift:145-175` | Listens to `NSApplication.didChangeScreenParametersNotification` and reallocates screens. |
| **Phase 5** | Integration tests verifying `SLSTransaction` batching, space switching, window ordering | `[COMPLETED]` | **Partially Implemented / Mocked** | `Phase5IntegrationTests.swift:1-365` | Tests pass, but operate on **fictitious window IDs** (`1001`, `1002`, `501`, `601`, `901`) rather than interacting with real macOS WindowServer windows. |
| **Phase 5** | Stress testing Mach IPC dummy responder (>200,000 req/s, 10,000 burst in 0.048s) | `[COMPLETED]` | **Partially Implemented / Mocked** | `Phase5IntegrationTests.swift:14-251` | Tests pass, but execute against a **private in-process port** (`mach_port_allocate`) rather than `bootstrap_check_in("com.apple.dock.server")`. |
| **Phase 5** | Concurrent multi-threaded Mach IPC RPC validation (4 parallel workers) | `[COMPLETED]` | **Partially Implemented / Mocked** | `Phase5IntegrationTests.swift:205-251` | Tests verify concurrent Mach message transmission, but similarly run against in-process fallback ports. |
| **Phase 5** | Standalone resilient supervisor executable (`omniblack-watchdog`) | `[COMPLETED]` | **Fully Implemented** | `Sources/omniblack-watchdog/main.swift`, `WatchdogSupervisor.swift` | Compiles into dedicated executable, monitors daemon PID, forwards signals, handles exit codes. |
| **Phase 5** | Subcommand and CLI flag in primary daemon (`omniblackd --watchdog`) | `[COMPLETED]` | **Fully Implemented** | `omniblackd/main.swift:115-132` | CLI parser recognizes `--watchdog` and `watchdog` subcommand and delegates to supervisor. |
| **Phase 5** | Automatic crash detection, dead-name recovery, multi-tier Dock restoration | `[COMPLETED]` | **Partially Implemented / Stubbed** | `WatchdogSupervisor.swift:233-288` | Crash detection and Dock restoration work. **Dead-name port recovery is dead code** (never invoked). |
| **Phase 5** | Automated build and codesigning script (`scripts/build_and_sign.sh`) | `[COMPLETED]` | **Fully Implemented** | `scripts/build_and_sign.sh:1-170` | Builds `-c release`, signs with ad-hoc or specified identity, embeds `entitlements.plist`, verifies with `codesign -dvv` and `codesign -d --entitlements`. |
| **Phase 5** | Production installer script (`scripts/install.sh`) | `[COMPLETED]` | **Fully Implemented** | `scripts/install.sh:1-140` | Checks permissions, installs binaries to `/usr/local/bin`, installs launchd plists/scripts to `/usr/local/share/omniblack/`. |
| **Phase 5** | Swift 6 Strict Concurrency Standards (`.swiftLanguageMode(.v6)`, 0 warnings) | `[COMPLETED]` | **Fully Implemented** | `Package.swift:33-43`, Compiler Output | Compiles with 0 warnings under `-strict-concurrency=complete`. |
| **Phase 5** | 100% test pass rate (94 tests across 5 suites passing) | `[COMPLETED]` | **Fully Implemented** | `swift test` execution | 94/94 tests pass cleanly in ~0.18s. |

---

## 3. Comprehensive Forensic Catalog of Stubs, Fakes, Mocks & Dummy Returns

### Category A: Dummy Returns & Hardcoded Stubs

1. **`OmniBridge_DockMachDemux` Generic Stub**:
   - **File**: `Sources/OmniBridge/OmniBridge.c`
   - **Lines**: 452–465
   - **Verbatim Code**:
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
   - **Impact**: All MIG routines (except 96519) return a hardcoded 36-byte `KERN_SUCCESS` struct without inspecting parameters or performing any state change.

2. **Hardcoded Screen Real Estate Values (Routine 96519)**:
   - **File**: `Sources/OmniBridge/OmniBridge.c`
   - **Lines**: 436–449
   - **Verbatim Code**:
     ```c
     reply_96519->head.msgh_id = 96619;
     reply_96519->retCode = KERN_SUCCESS;
     reply_96519->rect = CGRectZero;
     reply_96519->orientation = 1; /* orientation: bottom */
     reply_96519->pinning = 2;     /* pinning: center */
     ```
   - **Impact**: Returns dummy geometry (`CGRectZero`) to trick WindowServer into releasing the screen margin reserved for the Dock. While intentional for Dock removal, orientation and pinning are hardcoded magic constants.

3. **Lossy Dynamic Fallback in `OmniBridge_TransactionSetWindowLockedBounds`**:
   - **File**: `Sources/OmniBridge/OmniBridge.c`
   - **Lines**: 314–323
   - **Verbatim Code**:
     ```c
     /* Fallback: use SLSTransactionSetWindowTransform if locked bounds is unavailable */
     if (p_SLSTransactionSetWindowTransform) {
         CGAffineTransform t = CGAffineTransformMakeTranslation(bounds.origin.x, bounds.origin.y);
         p_SLSTransactionSetWindowTransform(cid, wid, t);
     }
     ```
   - **Impact**: If `SLSTransactionSetWindowLockedBounds` is unresolved in the host OS, the fallback only translates the origin (`x`, `y`), completely ignoring `bounds.size.width` and `bounds.size.height`. Windows will not be resized.

---

### Category B: Incomplete MIG Demux & Faked IPC Protocol

1. **Unfulfilled Minimize Routine `96507`/`96508`**:
   - **Claim in PLAN.md line 67**: `"96507 / 96508 (MinimizeWindowWithTitle): Trigger OmniBlack tiling minimize action."`
   - **Reality**: `OmniBridge.c:452` intercepts routine 96507/96508 in the default fallthrough stub and returns `KERN_SUCCESS`. It triggers **zero** minimization logic, emits no events, and communicates nothing to `OmniCore`.
2. **Unfulfilled Restore Routine `96509`**:
   - **Claim in PLAN.md line 68**: `"96509 (RestoreWindowWithOrder): Restore tiled window."`
   - **Reality**: `OmniBridge.c:452` intercepts routine 96509 in the default fallthrough stub. It restores nothing.
3. **Unfulfilled Wallpaper Routine `96547`/`96548`**:
   - **Claim in PLAN.md line 70**: `"96547 / 96548 (Get/SetDesktopForDisplayAndSpace): Delegate to OmniBlack wallpaper manager."`
   - **Reality**: No delegation exists. Routine 96547 is a Mach RPC getter expecting a dictionary payload describing the desktop image path and display properties. Returning an empty 36-byte status reply causes calling applications or system services to receive an invalid NDR payload.
4. **Missing MIG Logging**:
   - **Claim in PLAN.md line 64**: `"Expand OmniBridge_DockMachDemux to log incoming MIG routine IDs for monitoring."`
   - **Reality**: Line 421 has zero logging statements. Incoming routine IDs are silently swallowed.

---

### Category C: Simulated / Mocked Hardware & User Interaction

1. **Missing `MultitouchSupport.framework`**:
   - **Claim in PLAN.md line 98**: `"Intercept multi-touch raw trackpad events (MultitouchSupport.framework / SkyLight gesture taps)."`
   - **Reality**: `grep -rn "MultitouchSupport" Sources/` returns zero hits. `MultiTouchGestureEngine.swift` is a pure mathematical state machine (`feedTouch(id:position:phase:)`).
   - In `Sources/omniblackd/main.swift` lines 330–355:
     ```swift
     let gestStatus = OmniBridge_RegisterForSystemGestures(conn)
     if gestStatus != .success {
         print("[-] SkyLight system gestures registration: status \(gestStatus.rawValue) (using MultiTouch fallback)")
     }
     ```
     There is **no fallback code**. The gesture engine is only wired if `--simulate-gesture` is explicitly passed via the CLI:
     ```swift
     if let gestureType = simulateGesture {
         // Runs 60 simulated synthetic frames and prints to stdout
     }
     ```
   - In normal background daemon operation, trackpad gestures are never ingested or dispatched.

2. **Hardcoded Mission Control Demo Mock**:
   - **Location**: `Sources/omniblackd/main.swift` lines 298–328
   - **Code**:
     ```swift
     if simulateOverview || overviewCommand != nil {
         let overviewEngine = MissionControlOverviewEngine()
         let fakeWindows: [(id: UInt32, title: String, frame: CGRect)] = [
             (101, "Terminal", CGRect(x: 100, y: 100, width: 800, height: 600)),
             (102, "VSCode", CGRect(x: 950, y: 100, width: 900, height: 1000)),
             (103, "Chrome", CGRect(x: 100, y: 750, width: 800, height: 400)),
             (104, "Music", CGRect(x: 1900, y: 100, width: 600, height: 500)),
         ]
         for fw in fakeWindows {
             overviewEngine.registerManagedWindow(id: fw.id, initialFrame: fw.frame, title: fw.title)
         }
         overviewEngine.toggleOverview(screenBounds: CGRect(x: 0, y: 0, width: 2560, height: 1440))
         for frame in 1...60 {
             let positions = overviewEngine.step(dt: 1.0 / 120.0)
         }
         exit(0)
     }
     ```
   - **Impact**: Real window overview does not exist. The overview engine is only populated with 4 hardcoded fake windows, simulated for 0.5s, and then immediately terminates the process. During normal daemon execution, no windows are ever registered with `overviewEngine`.

---

### Category D: Disconnected Components & Architectural Facades

1. **The Tiling Engine Disconnect**:
   - `Sources/OmniCore/DwindleLayoutEngine.swift` contains a complete implementation of Fibonacci/dwindle tiling, tree splitting, directional navigation, and transaction generation.
   - However, searching `Sources/omniblackd/main.swift` reveals that `DwindleLayoutEngine`, `DwindleTree`, and `DwindleNode` are **never instantiated, never imported, and never referenced**:
     ```bash
     $ grep -rn "DwindleLayoutEngine" Sources/omniblackd/
     # Output: (zero matches)
     ```
   - OmniBlack does not track open windows, does not intercept window creation/destruction events, does not calculate layout tiles on window open, and does not apply layouts to live windows.
2. **Missing `BinarySpacePartitionTree`**:
   - `PLAN.md` line 83 explicitly claims: `Implement DwindleTree / BinarySpacePartitionTree (BSP) with configurable split ratios...`
   - `BinarySpacePartitionTree` does not exist as a class, struct, or protocol in the entire codebase. Only `DwindleTree` exists.
3. **Missing Exponential Backoff in Watchdog**:
   - `PLAN.md` line 74 explicitly claims: `Provide auto-restart budget with exponential backoff and dead-name port recovery.`
   - In `Sources/OmniCore/WatchdogSupervisor.swift` lines 334–352:
     ```swift
     if currentRestarts < maxRestarts {
         currentRestarts += 1
         print("[Watchdog] Restarting managed process (attempt \(currentRestarts)/\(maxRestarts))...")
         do {
             try launchManagedProcess()
         } catch { ... }
     }
     ```
     No `Thread.sleep`, no `Task.sleep`, no backoff multiplier. A failing daemon will trigger an instantaneous tight restart loop.

---

### Category E: Unused Dead Code / Uncalled Symbols

The C bridge (`Sources/OmniBridge/OmniBridge.c`) defines multiple dynamic symbol wrappers which are compiled into the binary but **never referenced or called from Swift**:

| Symbol in `OmniBridge.c` | Description | Swift Invocation Status |
| :--- | :--- | :--- |
| `OmniBridge_SetWindowPosition` | `SLSSetWindowPosition` wrapper | **Dead code** (never called) |
| `OmniBridge_SetWindowSize` | `SLSSetWindowSize` wrapper | **Dead code** (never called) |
| `OmniBridge_RaiseWindow` | `SLSOrderWindow` wrapper | **Dead code** (never called) |
| `OmniBridge_FocusWindow` | `SLSSetWindowFocus` wrapper | **Dead code** (never called) |
| `OmniBridge_CaptureWindowContents` | `SLSCopyWindowProperty` wrapper | **Dead code** (never called) |
| `OmniBridge_ResetUniversalOwner` | Clears universal owner connection | **Dead code** (never called) |
| `OmniBridge_SetOtherUniversalConnection`| Sets secondary universal connection | **Dead code** (never called) |
| `OmniBridge_CopyWindowsWithOptionsAndTags`| Enumerates SkyLight windows by tag | **Dead code** (never called) |
| `OmniBridge_CopySpacesForWindows` | Retrieves spaces for window array | **Dead code** (never called) |
| `OmniBridge_GetWindowLevel` | Retrieves window z-index level | **Dead code** (never called) |
| `OmniBridge_GetWindowPID` | Retrieves owning PID for window | **Dead code** (never called) |
| `OmniBridge_RequestDeadNameNotification`| `mach_port_request_notification` | **Dead code** (never called) |
| `OmniBridge_ReceiveDeadNameNotification`| Mach dead-name message parser | **Dead code** (never called) |

---

## 4. Packaging, Signing & Distribution Audit

### `scripts/build_and_sign.sh`
- **Verification**: Executed `./scripts/build_and_sign.sh --release "-"`
- **Result**:
  ```text
  [+] Build completed successfully.
  [+] Applying entitlements and signing: .build/release/omniblackd
  [+] Applying entitlements and signing: .build/release/omniblack-watchdog
  [+] Validating signatures:
  .build/release/omniblackd: valid on disk
  .build/release/omniblackd: satisfies its Designated Requirement
  .build/release/omniblack-watchdog: valid on disk
  .build/release/omniblack-watchdog: satisfies its Designated Requirement
  [+] Validating entitlements:
  <key>com.apple.private.sky-light.universal-owner</key><true/>
  <key>com.apple.private.dock.server</key><true/>
  ```
- **Finding**: The build and signing script is well-structured and functional. It correctly applies `entitlements.plist` via ad-hoc signing (`-s -`) and verifies the embedded XML keys.

### `scripts/install.sh`
- **Target Directories**: `/usr/local/bin` and `/usr/local/share/omniblack/`
- **Finding**: Correctly checks for `root` permissions, installs binaries with `install -m 755`, sets up helper scripts and plists.

### `entitlements.plist`
- Embeds:
  - `com.apple.private.sky-light.universal-owner` = `true`
  - `com.apple.private.dock.server` = `true`
  - `com.apple.private.tcc.allow` = `kTCCServiceAccessibility`
- **Runtime Restriction (SIP / AMFI)**:
  Under default macOS security (SIP enabled, AMFI enforced), ad-hoc signatures claiming `com.apple.private.*` entitlements are **rejected by the kernel** (`taskgated` / AMFI). The binary will either crash on launch or fail to acquire the Mach service. OmniBlack strictly requires `amfi_get_out_of_my_way=1` or `boot-args="-arm64e_preview_abi"` + disabled AMFI. `omniblackd --check-env` correctly identifies this, but users must be aware that the binaries cannot run under standard macOS configurations.

---

## 5. Test Suite Forensic Analysis

### Execution Result
- Command: `swift test`
- Total tests executed: 94
- Total failures: 0
- Execution duration: ~0.18 seconds

### Forensic Reality Behind Test Pass Rates

While 94 tests pass, forensic analysis reveals what is actually being tested versus what is mocked or synthesized:

1. **`Phase5IntegrationTests.swift` (Lines 14–251) — Mach IPC Stress Tests**:
   - **Claimed**: Stress testing Mach IPC dummy responder handling burst traffic (>200,000 req/s).
   - **Forensic Reality**: The test server does NOT check in with `bootstrap_check_in("com.apple.dock.server")`. In line 82 of `Phase5IntegrationTests.swift`, it calls:
     ```swift
     mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &serverPort)
     ```
     The 10,000 requests are sent to a **private in-process Mach port** between two local threads within the unit test runner. This measures raw Mach message throughput on macOS, but tests zero interactions with the macOS WindowServer or Apple Dock IPC subsystem.
2. **`Phase5IntegrationTests.swift` (Lines 257–323) — Window Transaction Tests**:
   - Operates on arbitrary fabricated window IDs: `1001`, `1002`, `1003`, `501`, `601`.
   - Verifies that Swift structs record bounds and transforms in memory, but does not verify whether WindowServer accepts or commits these transactions.
3. **`Phase5IntegrationTests.swift` (Lines 355–364) — Space Manager Batch Move**:
   - Operates on synthetic window IDs `[901, 902, 903, 904]`.
   - Verifies array filtering in Swift, but calls no WindowServer space allocation routines.

---

## 6. Adversarial Attack Surface & Failure Modes

1. **Kernel / AMFI Rejection on Standard macOS**:
   - Attempting to run `omniblackd` without `amfi_get_out_of_my_way=1` will result in kernel code-signing denial (`SIGKILL (COREDUMP)` or `CS_KILLED`) due to unentitled use of `com.apple.private.sky-light.universal-owner`.
2. **Dock Deadlock and Window Anomalies**:
   - Because 51 of 52 MIG routines return generic 36-byte replies, any system service (e.g. `ControlCenter`, `SystemUIServer`, or Cocoa applications) calling routines expecting structured output (such as `96547` for desktop spaces or routines expecting window geometry) will receive an unexpected NDR record, potentially crashing or locking up the calling thread.
3. **Watchdog CPU Starvation Loop**:
   - Because `WatchdogSupervisor.swift` has no exponential backoff delay, if `omniblackd` terminates due to missing permissions or invalid runtime arguments, the supervisor will execute rapid restarts until the budget is exhausted within milliseconds.
4. **Complete Inability to Tile Live Windows**:
   - A user running `omniblackd` expecting a tiling window manager will observe that newly spawned application windows (Terminal, Finder, Safari) remain completely floating and unmanaged.

---

## 7. Actionable Remediation Roadmap

To elevate OmniBlack from a collection of isolated libraries and stubs into an authentic tiling window manager, the following engineering tasks must be undertaken:

1. **Connect `DwindleLayoutEngine` to `omniblackd`**:
   - Implement an active window tracking loop using `CGWindowListCopyWindowInfo` and SkyLight workspace notifications.
   - Wire `DwindleLayoutEngine.insert()` and `remove()` to live window creation and destruction events.
   - Commit layout changes via `WindowTransactionContext.commit()`.
2. **Implement Real Trackpad Ingestion**:
   - Dynamically load `/System/Library/PrivateFrameworks/MultitouchSupport.framework` via `dlopen`.
   - Bind `MTRegisterContactFrameCallback` to stream real touch contacts into `MultiTouchGestureEngine`.
3. **Flesh Out MIG Demuxer Handlers**:
   - Inspect payloads for `96507`/`96508` (extract window ID and invoke minimize).
   - Implement structured reply for `96547` returning current display desktop configuration.
   - Add logging to `OmniBridge_DockMachDemux`.
4. **Implement Exponential Backoff in Watchdog**:
   - Add exponential backoff sleep (`usleep(useconds_t(100_000 * pow(2.0, Double(currentRestarts))))`) prior to relaunching.
5. **Connect Dead-Name Mach Notifications**:
   - Invoke `OmniBridge_RequestDeadNameNotification` and `OmniBridge_ReceiveDeadNameNotification` in the watchdog to safely monitor port deaths.

---
**Report compiled by `teamwork_preview_auditor_1`**.
