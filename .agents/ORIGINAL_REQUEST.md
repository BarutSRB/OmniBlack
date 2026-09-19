# Original User Request

## 2026-09-18T09:16:41Z

Perform an exhaustive, source-code-grounded audit of the OmniBlack codebase against the architectural milestones and tasks in PLAN.md. Do not trust the markdown checkboxes or documentation claims; inspect the actual source code implementation across Swift, C, and shell scripts to determine what is genuinely built, what is stubbed, and what is missing.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. Independent Code-Level Audit of PLAN.md Milestones
Inspect all source files in `Sources/` (`OmniCore`, `OmniBridge`, `OmniUI`, `omniblackd`, `omniblack-watchdog`), `Tests/`, and `scripts/` to verify actual code implementation against each milestone in `PLAN.md`:
- **Phase 0 (Groundwork)**: Swift 6 concurrency, package structure, build scripts, tests.
- **Phase 1 (Universal Ownership & Mach IPC)**: Bootstrap check-in for `com.apple.dock.server`, Mach dummy demuxer handling of MIG routines (96501, 96507/96508, 96509, 96519, 96547/96548), watchdog fail-safe recovery.
- **Phase 2 (Atomic GPU Compositor & Tiling Engine)**: `DwindleTree`, `BinarySpacePartitionTree`, directional navigation, floating exclusions, `SLSTransaction` batching, and `applyLayout`.
- **Phase 3 (Physical Dynamics & Gestures)**: Multi-touch raw trackpad event ingestion, C0/C1 velocity continuity handoff, Mission Control curves, overview grid, 120Hz display link.
- **Phase 4 (Hardware UI & Shell)**: Native `CALayer.rimColor` borders, `CGSAddWindowToWindowMovementGroup`, status bar window, multi-display desktop wallpaper window.
- **Phase 5 (Verification & Packaging)**: Integration tests, stress test suite, supervisor recovery, codesigning scripts, and installer.

### R2. Identification of Stubs, Fakes, and Partial Implementations
Actively check for:
- Empty functions, placeholder return statements (e.g. returning dummy success without performing operations).
- Incomplete MIG routine dispatches.
- Missing private symbol bindings or unloaded dynamic libraries.
- Mocked or simulated logic in production targets rather than actual system interop.

### R3. Verification Matrix & Evidence Report
Generate a complete, structured verification matrix:
- For every task in `PLAN.md`, specify status: `Fully Implemented`, `Partially Implemented / Stubbed`, or `Missing / Unimplemented`.
- Provide exact source code references (`file path`, line numbers, function/type names) proving each status.
- Document any discrepancies between `PLAN.md` claims and actual codebase reality.

## Acceptance Criteria

### Audit Rigor & Verification
- [ ] Every task in `PLAN.md` (Phases 0 through 5) is audited against actual source code files in `/Users/barut/OmniBlack`.
- [ ] Zero claims from markdown files (`PLAN.md`, `README.md`, etc.) are taken as proof; every finding is backed by source code citations (`Sources/`, `Tests/`, `scripts/`).
- [ ] All stubbed methods, hardcoded dummy returns, or missing functionality are cataloged with specific line numbers.
- [ ] A comprehensive report and gap matrix are produced detailing what is done, what is partially done, and what remains.

## 2026-09-18T10:20:57Z

Complete the full end-to-end implementation of the OmniBlack macOS window manager and shell. Eliminate all stubs, dummy returns, and simulations across Mach IPC, the daemon tiling loop, gesture ingestion, and the overview grid so that OmniBlack operates as a genuinely functional, standalone tiling desktop environment.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. Daemon Tiling Loop & Live Window Management
- Wire `DwindleLayoutEngine` and `DwindleTree` directly into `Sources/omniblackd/main.swift`.
- Query and track active system windows dynamically on display using WindowServer / SkyLight APIs (`CGWindowListCopyWindowInfo` / SkyLight notifications).
- Ingest window creation, destruction, focus changes, and display bounds changes into the tree.
- Dispatch window coordinate and size adjustments through atomic `SLSTransaction` batches with `PhysicsEngine` animation.

### R2. Replace Mach IPC Dummy Stubs with Real Dispatches
- In `Sources/OmniBridge/OmniBridge.c`, replace the blanket `KERN_SUCCESS` 36-byte stub for the 51 MIG routines:
  - Wire `96501` (`BounceAppTile`) to real handling.
  - Wire `96507` / `96508` (`MinimizeWindowWithTitle`) to parse the target window ID and invoke OmniBlack's tiling minimize action.
  - Wire `96509` (`RestoreWindowWithOrder`) to restore the minimized window into the active workspace tree.
  - Wire `96547` / `96548` (`Get/SetDesktopForDisplayAndSpace`) to delegate to `DesktopShellManager`.
  - Add active MIG request logging for diagnostics and monitoring.

### R3. Live Multi-Touch Trackpad Event Ingestion
- Replace synthetic CLI gesture simulation with live multi-touch input capture.
- Dynamically load and hook the private `MultitouchSupport.framework` (`MTRegisterContactFrameCallback` / `MTDeviceCreateDefault`) or SkyLight gesture streams (`SLSWindowRegisterForSystemGestures`).
- Dispatch real 3-finger horizontal swipes to `WorkspaceSwipeCoordinator` and 3/4-finger vertical swipes to Mission Control overview mode.

### R4. Production Mission Control Overview Integration
- Remove the static 4-dummy-window demo and `exit(0)` call in `omniblackd/main.swift`.
- Connect `OverviewLayoutEngine` to the live list of currently managed windows across spaces.
- Support interactive clicking or gesture release to select and focus a window from the overview grid.

### R5. Watchdog Exponential Backoff & Fault Resilience
- Implement true exponential backoff in `WatchdogSupervisor.swift` during rapid crash restarts (e.g. 1s -> 2s -> 4s -> 8s up to max backoff) before triggering Apple Dock restoration fallback.
- Ensure dead-name port deallocation logic runs cleanly on unexpected daemon termination.

### R6. Build Integrity & Verification
- Maintain zero warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).
- Pass all unit and integration test suites without regressions.
- Verify release binary compilation (`swift build -c release`).

## Acceptance Criteria

### Live Functionality & Zero Stubs
- [ ] `DwindleLayoutEngine` is active in `omniblackd` and positions real application windows on screen.
- [ ] Mach IPC demuxer parses incoming MIG payloads for minimize (96507/96508) and restore (96509), executing real layout updates instead of static 36-byte stubs.
- [ ] Trackpad gesture stream is wired to live system touch events (no reliance solely on CLI `--simulate-gesture`).
- [ ] Overview mode operates on real managed windows without hardcoded window IDs or termination.
- [ ] Watchdog implements exponential backoff on consecutive crash loops.
- [ ] Full project builds cleanly (`swift build` & `swift build -c release`) with 0 warnings.
- [ ] 100% of tests pass under `swift test`.
- [ ] Verification script or test demonstrates that zero placeholder dummy returns remain in critical paths.

## 2026-09-19T01:19:40Z

Implement the complete feature suite for OmniBlack:

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. Tabbed / Grouped Containers in Dwindle BSP & Live Window Manager
- Extend `DwindleNode` to support tabbed containers (`tabbedWindows: [WindowInfo]`, `activeTabIndex: Int`, `isTabbed: Bool`).
- Add tree operations to `DwindleTree`:
  - `groupIntoTab(windowID:targetID:)`
  - `groupInDirection(windowID:direction:)`
  - `ungroup(windowID:)`
  - `cycleTab(windowID:forward:)`
  - `selectTab(windowID:index:)`
  - `moveWindowInDirection(windowID:direction:)`
- In `DwindleLayoutEngine` and `LiveWindowManager`:
  - Grouped windows share the same solved bounding rect.
  - In `applyLayout`, atomically order active tab front (`.above`) and order inactive tabs behind (`.below`) or hide them so they never obstruct.

### R2. Strict Single-Border Enforcement (Zero Background Surfaces)
- Strictly enforce `singleBorderOnly = true` in `HardwareBorderManager`.
- Remove legacy multi-border tracking dictionaries and any paths creating borders for unfocused windows.
- Exactly one `HardwareBorderWindow` exists in WindowServer, tracking the currently focused window. When focus is lost, order it out.

### R3. Declarative TOML Configuration Engine & Live Hot-Reloading
- Create native Swift TOML parser/serializer in `OmniCore` (`OmniConfig.swift`).
- Supports `~/.config/omniblack/config.toml` covering:
  - `[borders]`: enabled, width, color, radius.
  - `[dwindle]`: defaultSplitRatio, splitWidthMultiplier, smartSplit, innerGap, outerGap, singleWindowMode.
  - `[rules]`: float list, ignore list.
  - `[[hotkeys]]`: binding (e.g. "Option+h", "Option+Left Arrow") and action.
- Implement `ConfigWatcher` with `DispatchSourceFileSystemObject` for debounced hot-reloading without daemon restarts.

### R4. Restricted & Private SkyLight Hotkey Engine
- Bind private SkyLight SPIs (`_SLSEventTapCreate`, `_SLSSetEventTapTimeout`, `_SLSSetGlobalHotKeyOperatingMode`) in `OmniBridge`.
- Set operating mode to `kOmniGlobalHotKeyEnable = 0`.
- Implement `SkyLightHotkeyEngine` in `OmniCore` with `.cgSessionEventTap` interception, CFRunLoop source integration across `.commonModes` and `kCFRunLoopDefaultMode`, with 0 timeout (immune to app beachballs and `kCGEventTapDisabledByTimeout`).
- Auto-recovery callback returning `nil` on disabled events to drop invalid dummy events.

### R5. Restricted WindowServer Hardware Downscaling Transforms
- Implement `setTile(wid:targetBounds:physicalSize:)` in `WindowTransactionContext`:
  - If a target app window has minimum size limits (`kAXMinimumWindowSize` or AppKit constraints) and cannot shrink to fit target bounds, calculate exact scale factors `scaleX = targetBounds.width / physSize.width` and `scaleY = targetBounds.height / physSize.height`.
  - Atomically commit affine hardware scaling transform via `SLSTransactionSetWindowTransform` with `max(0.001, ...)` positive lower-bound clamping and zero double translation.
  - Integrated into `LiveWindowManager.applyPhysicalFrame` and `CompositorAnimationLoop.step` via `physicalSizeProvider`.

### R6. Runtime IPC Control Socket (UNIX Domain Socket)
- Server at `~/.config/omniblack/omniblack.sock`.
- JSON-RPC protocol supporting commands (`focus`, `swap`, `move`, `group_tab`, `ungroup_tab`, `cycle_tab`, `select_tab`, `toggle_fullscreen`, `toggle_floating`, `toggle_overview`, `get_state`, `set_border`, `reload_config`).
- Add `msg` CLI subcommand to `omniblackd` (e.g. `omniblackd msg focus left`, `omniblackd msg swap right`).

### R7. Swift 6 Concurrency & Verification
- Strict Swift 6 compliance (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) with 0 warnings.
- Comprehensive test suites in `Tests/OmniCoreTests/` covering all new components.
- Pass `swift test` (267/267 tests pass across 21 suites).
