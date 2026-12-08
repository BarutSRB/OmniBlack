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

## 2026-09-19T06:25:36Z

Implement borders that hug the focused window and Hyprland-style animations in OmniBlack, resolving ring clipping at straight edges, fixing animation timebase/transforms/snapping, and adding diagnostic probes.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Context & Key Problems

1. **Border Clipping**: Ring drawn with `CALayer.rimWidth/rimColor/cornerRadii` renders outside the layer's rounded edge. OmniBlack sizes border `NSWindow` equal to target frame, so the rim is clipped on straight edges.
2. **Animation Inactivity**: Mach ticks timebase bug in `OmniBridge.c:1428`, missing translation transforms in `CompositorAnimationLoop.swift:169` (`setTile` is scale/identity only), and unconditional snap in `LiveWindowManager.swift:1272` (AX writes rect and commits `setTile(final)` immediately after registering spring).

## Requirements

### R0. Diagnostic Probes & Transform Semantics Validation
- Implement `omniblackd --probe-primitives [--target <wid>]` to verify Universal Owner claims and validate WindowServer transform behavior.
- Support testing `Translation(-500,-300)` and `Concat(Translation(-500,-300), Scale(2,2))` on a test panel and on foreign windows.
- Encapsulate transform logic in `WindowVisualTransform` supporting `TransformSemantics` (`.absolute` default, `.relativeToFrame` fallback).
- Never commit `.identity` transforms for resting windows; resting transform must map screen to window-local coordinates (`Translation(-frame.origin.x, -frame.origin.y)`).

### R1. Border Geometry, Hosting, Ordering & Tracking
- **Border Geometry**: Create `Sources/OmniCore/BorderGeometry.swift` implementing `clearance(width:scale:) = ceil(w * s) / s` and `resolve(windowFrame:rimWidth:scale:)`. Provide `CGRect.roundedToPhysicalPixels(scale:)`.
- **Hosting**: Refactor `HardwareBorderView` to host the rim on a dedicated `rimLayer` sublayer with `.continuous` corner curve. Update `HardwareBorderWindow` (as `NSPanel`) to store `windowFrame` and `surfaceFrame`, positioning with `frame = surfaceFrame`. Remove `NSAnimationContext` glide.
- **Ordering**: Implement `reorder()` using `SLSTransactionOrderWindow` to place the border window below (or above based on config) the target window at the target's window level.
- **Tracking & Focus**: In `HardwareBorderManager`, calculate backing scale from screen containing window frame center. Add color fade via `CABasicAnimation`. Remove old `CGWindowListCopyWindowInfo` polling and drive border exclusively from `LiveWindowManager.onFocusChanged`. Hide border on native fullscreen or fullscreen-in-layout.
- **Tile Inset Reservation**: In `DwindleLayoutEngine.swift` and `DwindleTree.swift`, add `windowInset: CGFloat` to `DwindleSettings` (`BorderGeometry.clearance(width, scale)`), insetting leaf rects in `solve()` (except fullscreen toggled windows).
- **Corner Radii & Notifications**: Expose `OmniBridge_CopyWindowCornerRadii` via `SLSWindowIteratorGetResolvedCornerRadii` in `OmniBridge`. Create `WindowServerEventObserver.swift` subscribing to SLS notifications 806/807/808/1508 to track moves, resizes, and order changes.

### R2. Animation Core & Compositor Pipeline
- **Timebase**: In `OmniBridge.c`, implement `OmniBridge_HostTimeToSeconds(uint64_t)` using cached `mach_timebase_info`. Drive `CompositorAnimationLoop.handleDisplayLinkTick` with `targetSeconds` and seed `lastTimestamp` properly.
- **Curves & Physics**: Create `Sources/OmniCore/AnimationCurve.swift` supporting spring and cubic-bezier curves (porting cubic-bezier solver). Add `SpringConfiguration` presets (`.hyprlandEasy`, `.hyprlandSnappy`). Update `PhysicsEngine` to support alpha tracks (for popin), presented rect tracking, settle hooks, and cancellation.
- **Window Visual Transforms & Atomic Transactions**: Update `WindowTransactionContext` to support `setVisualFrame(wid:visual:real:)`, `setRestingFrame(wid:frame:physical:)`, `moveWindowWithGroup`, and `clearLockedBounds`.
- **Eliminate Snapping**: In `LiveWindowManager.applyLayoutToDisplay`, when animating: pre-commit visual frame, issue single AX write, and set physics goal without committing `setTile(final)`. On settle, finalize with `setRestingFrame`. Add `commitRestingGeometry()` on startup and shutdown.
- **Display Link & Border Lockstep**: In `CompositorAnimationLoop.step`, batch window visual transforms and the focused border's own transform into a single `SLSTransaction` so ring and window move in lockstep without AppKit per-tick work. Start display link on demand and idle-stop after ~250ms.
- **Overview & Popin**: Refactor `DaemonOverviewController` to animate via `setVisualFrame` without calling `applyPhysicalFrame`. Add `windowsIn` popin (starting from 87% scale and alpha 0 -> 1) in `handleWindowCreated`.
- **Motion Policy**: Implement `MotionPolicy` / `AnimationPolicy` respecting config, `reduceMotion` accessibility preference, Universal Owner status, and `--no-animations` flag.

### R3. Configuration, IPC & Hot Reload
- **Configuration**: Extend `OmniConfig.swift` with `AnimationConfig` (`[animations]`, `[animations.beziers]`, `[animations.springs]`) and update `BorderConfig` with `order` and `follow_window_radius`.
- **Hot Reload & IPC**: Support hot-reloading curves, motion policy, border order/fade, and window inset in `main.swift`. Extend IPC socket server `get_state` to report animation state and add `set_animations` command.

## Acceptance Criteria

### Verification & Testing
- [ ] `swift build` passes with 0 warnings under Swift 6 strict concurrency checks.
- [ ] `swift test` passes with all existing and new test suites:
  - [ ] `BorderGeometryTests`: clearance calculation, surface expansion, pixel rounding, and zero-width edge case.
  - [ ] `WindowVisualTransformTests`: absolute semantics mapping, resting translation, scale concatenation, and degenerate rect safety.
  - [ ] `DisplayLinkTimebaseTests`: `OmniBridge_HostTimeToSeconds` accuracy and spring settling speed at 120Hz.
  - [ ] `AnimationCurveTests`: cubic bezier monotonicity/overshoot and spring configuration damping/frequency calculations.
  - [ ] `AnimatedLayoutCommitTests`: layout animation recording, single resting commit on settle, cancellation, and motion policy truth table.
  - [ ] `WindowServerEventObserverTests`: SLS notification event dispatch and mailbox coalescing.
  - [ ] Existing modified test suites (`Phase4Tests`, `SingleBorderConcurrencyAndLeakStressTests`, `HardwareDownscaleAdversarialTests`, `OmniConfigTests`, `LiveTilingAndCompositorStressTests`) updated and passing.
- [ ] `omniblackd --check-env` confirms hardware rims are available.
- [ ] `omniblackd --probe-primitives` successfully runs, claims Universal Owner, and executes transform diagnostic test.

## 2026-09-21T06:31:06Z

Reverse engineer and implement missing native macOS subsystems in OmniBlack to achieve feature parity with Niri (infinite horizontal scrolling column ribbon, multi-touch trackpad gestures, column tabs) and Hyprland (dynamic popin/slide animations, scratchpads/special workspaces, window rules v2), strictly adhering to OmniBlack's Restricted > Private > Public SPI hierarchy and Swift 6 strict concurrency.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

References:
- /Users/barut/OmniWM/Refrences/niri (Niri scrollable tiled Wayland compositor)
- /Users/barut/OmniWM/Refrences/Hyprland (Hyprland dynamic Wayland compositor)
- /Users/barut/OmniWM/Refrences/AeroSpace & /Users/barut/OmniWM/Refrences/yabai (macOS tiling and private CGS/SLS window management)
- /Users/barut/OmniWM/OmniRust1 & /Users/barut/OmniWM/docs (OmniWM layout engines, App Intents, and reverse-engineering notes)

## Requirements

### R1. Reverse-Engineering & Restricted SPI Parity
Analyze /Users/barut/OmniWM/Refrences and Sources/OmniBridge to identify and integrate private and restricted macOS interfaces (com.apple.dock.server Mach MIG routines, SkyLight.framework CGS/SLS symbols, and MultitouchSupport.framework), fully eliminating public AXUIElement / AppKit calls for window movement, sizing, stacking, and space/display assignment.

### R2. Niri Infinite Horizontal Scrolling Ribbon Engine
Implement a Niri-inspired horizontal column layout engine in Sources/OmniCore, supporting multi-display ribbons, window consumption into and expulsion from columns, tabbed column mode, configurable column width presets (e.g. 1/3, 1/2, 2/3, 1/1), and 120Hz continuous trackpad gesture scrolling via MultitouchSupport.

### R3. Hyprland Dynamic Animations & Special Workspaces
Extend OmniCore physics and compositor animation loops with Hyprland-grade animations (popin, slide, fade with configurable cubic-bezier and spring curves), toggleable special workspaces (scratchpads), dynamic window rules v2 matching application IDs and window properties, and interactive split ratio adjustments.

### R4. CLI & IPC Integration
Expose ribbon navigation, column operations, scratchpad toggles, and layout switching through omniblackd's Unix domain socket JSON-RPC interface and CLI subcommands.

## Acceptance Criteria

### Build & Strict Concurrency Standards
- [ ] Clean build via swift build and swift build -c release under Swift 6 mode (.swiftLanguageMode(.v6) / -strict-concurrency=complete) with 0 errors and 0 warnings.
- [ ] All unit and integration tests pass via swift test.

### Architectural & Zero-Stub Compliance
- [ ] Zero stub policy: Production paths (Sources/) contain real, functional implementations with no empty dummy returns.
- [ ] Adherence to the API Selection Hierarchy: window manipulation strictly relies on restricted and private SPIs, with zero public AXUIElement mutations in production paths.
- [ ] Atomic batching: All window transforms, ordering, and geometric transitions committed atomically via SLSTransaction.

### Functional Verification
- [ ] Niri column solver tests verify column layout math, dynamic window consumption/expulsion, tab cycling, and ribbon viewport boundaries.
- [ ] Physics engine tests verify animation curves, settle detection, interruption handling, and popin transforms.
- [ ] Diagnostic verification via omniblackd --probe-primitives and CLI IPC commands.

## 2026-09-21T07:14:41Z

I need you to stop after M1 passes.
Once Milestone M1 passes its verification gates (Reviewers, Challengers, and Forensic Auditor), DO NOT proceed to Milestone M2. Finalize Milestone M1, update GATE_STATUS.md and progress.md, deliver the completion report to Sentinel, and conclude the run cleanly.


## 2026-09-21T07:14:36Z

User directive: Stop after M1 passes.
Once Milestone M1 passes its verification gates (Reviewers, Challengers, and Forensic Auditor), do not proceed to Milestone M2. Instruct orchestrator teamwork_preview_orchestrator_8 to finalize Milestone M1, write the final handoff and victory audit for M1, and terminate the teamwork run cleanly.

## 2026-09-22T03:40:31Z

Continue the OmniBlack project to implement the remaining milestones (M2 through M5), achieving complete functional parity with Niri (infinite horizontal scrolling column ribbon, multi-touch trackpad gestures, column tabs) and Hyprland (dynamic popin/slide animations, scratchpads/special workspaces, window rules v2), strictly adhering to OmniBlack's Restricted > Private > Public SPI hierarchy and Swift 6 strict concurrency. Milestone M1 (Restricted & Private macOS SPI Parity) has already passed and been certified.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

References:
- /Users/barut/OmniWM/Refrences/niri (Niri scrollable tiled Wayland compositor)
- /Users/barut/OmniWM/Refrences/Hyprland (Hyprland dynamic Wayland compositor)
- /Users/barut/OmniWM/Refrences/AeroSpace & /Users/barut/OmniWM/Refrences/yabai (macOS tiling and private CGS/SLS window management)
- /Users/barut/OmniWM/OmniRust1 & /Users/barut/OmniWM/docs (OmniWM layout engines, App Intents, and reverse-engineering notes)
- /Users/barut/OmniBlack/PROJECT.md (Authoritative 19-feature inventory and milestone roadmap)

## Completed Groundwork
- Milestone M0: Diagnostics, affine transform validation, and probe primitives (DONE).
- Milestone M1: Restricted & Private macOS SPI Parity (DONE — 100% elimination of public AXUIElement mutations in production paths, mutex-guarded Carbon PSN resolution, IEEE-754 sanitization, verified by independent Victory Auditor).

## Requirements for Remaining Milestones

### R2. Niri Infinite Horizontal Scrolling Ribbon Engine (Milestone M2)
Implement the Niri-inspired horizontal column layout engine in Sources/OmniCore:
- Data structures: ColumnWidth (.proportion, .fixed, presets 1/3, 1/2, 2/3, 1/1), ColumnDisplayMode (.normal, .tabbed), NiriColumn, NiriRibbon, NiriLayoutEngine.
- 2-pass vertical constraint solver distributing column heights under min/max constraints and weights (NiriAxisSolver.swift).
- Dynamic column operations: window consumption into adjacent columns (consumeWindow), window expulsion into new columns (expelWindow), column tab mode toggling, preset width cycling.
- Multi-display ribbons per display/workspace with independent usable tiling bounds.
- 120Hz continuous trackpad gesture scrolling via MultitouchSupport.framework contact frames, RibbonSwipeCoordinator with 1:1 displacement, momentum projection, and spring snapping to column boundaries.

### R3. Hyprland Dynamic Animations & Special Workspaces (Milestone M3)
Extend OmniCore physics and window management with Hyprland subsystems:
- Parameterized AnimationStyle (.popin(minPercent:), directional/auto .slide(direction:), .slideFade, .fade, .gnomed) and automatic closest monitor-edge detection.
- Unmapping / exit physics pipeline (dyingWindows) in LiveWindowManager stepping exit physics to completion before ordering windows out via SLSTransaction.
- SpecialWorkspaceManager supporting named scratchpads (special:<name>), WindowServer level stacking at floating level above tiled windows, slide/popin toggle transitions, backdrop dimming, display migration, and focus restoration.
- Regex-backed WindowRuleV2Engine matching app_id, appName, title, initialTitle, isFloating, isFullscreen, workspace, tag, and applying static/dynamic property overrides.
- Configuration integration in OmniConfig.swift for [[rules.v2]], windowrulev2 = [...], and [niri] TOML settings.

### R4. CLI & IPC Integration (Milestone M4)
Expose all ribbon, column, scratchpad, animation, and rule operations through omniblackd's Unix domain socket JSON-RPC interface and CLI subcommands:
- Methods: focus_column, move_column, consume_window, expel_window, set_column_width, set_layout, toggle_special_workspace, move_to_workspace, split_ratio, add_rule, get_rules, set_animation_style.
- CLI subcommands: omniblackd msg focus-col, omniblackd msg consume-col, omniblackd msg expel-col, omniblackd msg set-column-width, omniblackd msg togglespecialworkspace, omniblackd msg movetoworkspace special:<name>, omniblackd msg splitratio <delta>, omniblackd msg windowrulev2 "<rule>".

### R5. Comprehensive Verification & Acceptance Suite (Milestone M5)
- Clean build in debug and release (swift build, swift build -c release) under Swift 6 strict concurrency (.swiftLanguageMode(.v6) / -strict-concurrency=complete) with 0 errors and 0 warnings.
- 100% test pass rate across all new and existing unit, integration, and stress test suites (swift test).
- Strict zero-stub policy in Sources/ with zero public AXUIElement mutations in production paths.
- Atomic SLSTransaction batching for all window geometry and transform updates.

## Acceptance Criteria

### Build & Strict Concurrency Standards
- [ ] Clean build via swift build and swift build -c release under Swift 6 mode (.swiftLanguageMode(.v6) / -strict-concurrency=complete) with 0 errors and 0 warnings.
- [ ] All unit, integration, and challenger tests pass via swift test.

### Architectural & Zero-Stub Compliance
- [ ] Zero stub policy: Production paths (Sources/) contain real, functional implementations with no empty dummy returns.
- [ ] Adherence to the API Selection Hierarchy: window manipulation strictly relies on restricted and private SPIs, with zero public AXUIElement mutations in production paths.
- [ ] Atomic batching: All window transforms, ordering, and geometric transitions committed atomically via SLSTransaction.

### Functional Verification
- [ ] Niri column solver tests verify column layout math, dynamic window consumption/expulsion, tab cycling, and ribbon viewport boundaries.
- [ ] Trackpad gesture tests verify 120Hz continuous swipe displacement, momentum, and spring snap boundaries.
- [ ] Hyprland animation tests verify popin, slide, exit physics, and settle detection without visual glitches.
- [ ] Scratchpad tests verify show/hide toggles, focus restoration, and backdrop dimming.
- [ ] Window rules v2 tests verify regex matching and property application.
- [ ] IPC and CLI integration tests verify all new subcommands and socket methods.

## 2026-09-22T03:41:36Z

[REFERENCE DOCUMENTATION ADDED]
User provided reference documentation on Desktop: /Users/barut/Desktop/macosspacesrev.
This documentation and reverse-engineered artifacts have been merged directly into the project at:
`/Users/barut/OmniBlack/docs/macosspacesrev/`

Contents:
- `docs/macosspacesrev/GESTURE_INTAKE.md` (66 KB — Multi-touch hardware gesture intake, MultitouchSupport SPIs, touch lifecycle state machine, velocity smoothing, and continuous 120Hz gesture driving)
- `docs/macosspacesrev/SPACES_TRANSITION_APIS.md` (47 KB — SkyLight CGS/SLS Spaces transitions, display spaces UUID mapping, window spaces migration)
- `docs/macosspacesrev/ARCHITECTURE.md` (28 KB — Architecture and pipeline design)
- `docs/macosspacesrev/OMNIWM_VERTICAL_ADAPTATION.md` (67 KB)
- `docs/macosspacesrev/decompiled/` (Decompiled symbols and callgraphs for Dock, Multitouch, and SkyLight)

Please instruct subagents working on Milestone M2 (Niri trackpad gesture intake) and M3/M4 to consult `/Users/barut/OmniBlack/docs/macosspacesrev/` as primary reference material.

## 2026-09-22T11:50:23Z

Conduct an empirical verification, stress-testing audit, and comprehensive technical architecture and feasibility audit of OmniBlack's native Dock replacement subsystem and WindowServer hardware-composited animation pipeline compared against native macOS Dock.app, Niri, and Hyprland.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

Reference material:
- `/Users/barut/OmniWM/Refrences/niri` (Niri Wayland scrolling ribbon & animation engine)
- `/Users/barut/OmniWM/Refrences/Hyprland` (Hyprland Wayland compositor animations, physics oscillators, and window rules)
- `/Users/barut/OmniBlack/docs/` (WindowServer, SkyLight, and Dock reverse engineering catalogs)

## Requirements

### R1. Empirical Verification & Stress Audit of Dock Replacement Subsystem
Perform programmatic verification and stress analysis of OmniBlack's Mach IPC responder on `com.apple.dock.server` (handling all 52 MIG routines, IDs 96500–96551), launchd process termination/unloading resilience, and watchdog fail-safe recovery (`WatchdogSupervisor`). Explicitly verify and document all operational edge cases and broken macOS system capabilities when Apple's native `Dock.app` is unloaded (including native Cmd+Tab App Switcher, Spaces switching via `com.apple.dock.spaces`, and native Fullscreen transitions via `com.apple.dock.fullscreen`).

### R2. Empirical Verification & Parity Audit of WindowServer Animations
Stress-test and profile the 120Hz/ProMotion `CVDisplayLink` compositor loop, affine window transforms (`SLSTransactionSetWindowTransform`), physics oscillators (`HyprlandPhysicsEngine`), and continuous trackpad gesture scrolling (`RibbonSwipeCoordinator`). Resolve any concurrency or timing flakes in the test suite to achieve 100% test pass rates across all 845 tests. Measure and document frame pacing, hit-test coordinate synchronization during in-flight transforms, and settle stability compared to the native Linux Wayland compositors (Niri and Hyprland).

### R3. Comprehensive Technical Architecture & Feasibility Report
Produce an exhaustive, publication-grade engineering report delivered to `/Users/barut/Desktop/omniblack_architecture_audit.md`. The report must detail:
1. Exact subsystem breakdown between macOS `WindowServer`, `Dock.app`, and OmniBlack.
2. The fundamental differences between Linux Wayland compositing (direct GPU surface buffer control in Niri/Hyprland) and macOS WindowServer composition (closed display server scene graph, affine layer transforms).
3. The exact role of SIP and `com.apple.private.skylight.universal-owner` in cross-process window control and animation gating.
4. An actionable architectural roadmap with concrete implementation specifications for replacing the missing Dock services (custom Cmd+Tab overlay, Spaces XPC shim, Fullscreen coordinator) to achieve complete, standalone desktop independence.

## Acceptance Criteria

### Test Suite & Empirical Stability
- [ ] All 845+ unit, integration, and stress tests in `swift test` execute cleanly with 100% pass rate (0 failures).
- [ ] Mach responder stress burst benchmarks demonstrate stable response times without memory leaks or Mach port exhaustion.
- [ ] Watchdog backoff curves and fail-safe Apple Dock restoration pass empirical validation.

### Comparative Parity Analysis
- [ ] The deliverable `/Users/barut/Desktop/omniblack_architecture_audit.md` is created with complete, non-stubbed sections citing exact files and lines in `/Users/barut/OmniWM/Refrences/niri`, `/Users/barut/OmniWM/Refrences/Hyprland`, and `/Users/barut/OmniBlack`.
- [ ] The report clearly delineates what works today under stock macOS, what requires SIP-disabled / Universal Owner privileges, and what remains missing from `Dock.app`.
- [ ] A concrete, step-by-step engineering plan is provided for implementing the standalone Dock shims (Cmd+Tab, Spaces, Fullscreen).

## 2026-09-22T13:20:40Z

Use a very large team of agents.

Reverse engineer the macOS WindowServer binary and SkyLight framework subsystems in a SIP-disabled arm64e research environment, delivering exhaustive Mach MIG dispatch maps, clean C/Swift header interfaces for OmniBlack, and executable runtime diagnostic probes.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. Mach MIG IPC Subsystems & Port Reverse Engineering
Discover, extract, and document all WindowServer Mach bootstrap ports and MIG message dispatch tables (including base message IDs, routine names, argument/reply payload structures, and server stubs) across WindowServer, SkyLight, and related subsystems (such as `com.apple.dock.server` and `_CGSWindowServer`).

### R2. SkyLight Private Transaction & Event Subsystems
Reverse engineer the internal architecture of private SkyLight transaction mechanisms (`SLSTransaction*`), window geometry and surface transforms, layer ordering, and the universal owner / entitlement-gated event routing and spaces management pipelines.

### R3. Actionable Catalogs & Clean Interface Bindings
Produce machine-readable catalogs (JSON and Markdown) detailing all discovered symbols, offsets, routines, and data structures, along with clean, compilable C and Swift interface headers ready for integration with OmniBridge under Swift 6 strict concurrency.

### R4. Dynamic Introspection & Runtime Probing Toolchain
Develop and verify executable runtime inspection tools (DTrace scripts, LLDB automation scripts, and Mach message monitor probes) that run directly against the live WindowServer process in this SIP-disabled environment to trace, intercept, and validate IPC messages and display transactions.

## Acceptance Criteria

### Completeness & Structural Coverage
- [ ] Mach IPC catalog contains complete MIG subsystem definitions with verified routine IDs, message structures, and server handler stubs.
- [ ] SkyLight transaction pipeline, window transform math, and universal-owner entitlement checks are documented with full disassembly xrefs and parameter types.

### Code & Header Integrity
- [ ] All generated C and Swift interface headers compile cleanly with zero errors using `clang -fsyntax-only` and `swift build`.
- [ ] Interface definitions adhere to OmniBlack's API selection hierarchy and Swift 6 strict concurrency requirements.

### Runtime Verification
- [ ] At least one dynamic runtime probe (DTrace script or LLDB python harness) executes against the live WindowServer daemon and successfully records live transaction or IPC events without causing process instability.
- [ ] Cataloged MIG routine IDs and SkyLight symbols match the exported and internal addresses of the host macOS 27.2 system binaries.

## 2026-09-22T19:21:56Z

Reverse engineer and implement a native window and view layout resizing mechanism for third-party macOS applications into OmniBlack without texture squashing or public Accessibility (`AXUIElement`) APIs, operating faster than standard AX dispatch and enabling atomic/grouped multi-window resizes in an environment with SIP disabled.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. Reverse-Engineer and Implement Native Client View Layout Resizing
Investigate and benchmark viable mechanisms (evaluating in-process injection via Mach task ports/hooks, raw AX Mach message/MIG IPC bypassing the public AX framework, and WindowServer CGS connection event injection) to command third-party applications to reflow their internal view hierarchies to arbitrary requested dimensions, selecting the fastest and most robust path.

### R2. Replace Texture Transform Squashing in OmniCore
Replace the hardware scale downscaling fallback (`CGAffineTransform(scaleX:scaleY:)` in `WindowTransaction.swift:137–146`) with real view layout resizing so windows are tiled with true physical dimensions and crisp vector text rendering rather than blurry scaled backing textures or un-tiled small windows.

### R3. High-Performance and Grouped/Atomic Resize Pipeline
Provide an asynchronous or batched resize pipeline that supports atomic or grouped multi-window geometry adjustments and outperforms standard `kAXSizeAttribute` dispatch without blocking the main compositor thread.

## Acceptance Criteria

### Functional Verification on Live Applications
- [ ] Successfully resizes and triggers internal view reflow on running third-party macOS applications including Chrome, Safari, Calendar, and Commander One.
- [ ] Windows expand and shrink to arbitrary requested dimensions without aspect ratio distortion, un-tiled dead spaces, or decoupled mouse hover/click hit targets.
- [ ] Backing surfaces render at 1:1 crisp native resolution with zero texture downscaling transforms applied during steady-state tiling.

### Architecture & Compliance
- [ ] Strict adherence to OmniBlack's API selection hierarchy: zero public Accessibility API calls (`kAXSizeAttribute`, `AXUIElementSetAttributeValue`, and `OmniBridge_SetWindowSize` remain strictly banned in `RestrictedSPIParityTests.swift`).
- [ ] Grouped/atomic multi-window resizing operations execute without locking or blocking the compositor's main thread.
- [ ] Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`) with 0 compiler warnings and 0 errors across all production and test targets (`swift build` and `swift test` succeed).

## 2026-09-23T07:38:53Z

Refactor and fix OmniBlack's animation and compositor pipeline—remedying inverted transform math, eliminating snap-and-reverse layout transitions, resolving DisplayLink mutex deadlocks, and anchoring focus borders and gestures—to achieve seamless 120Hz animations matching OmniWM while leaving sizing (#3) untouched.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. WindowVisualTransform Semantics & Test Realignment
Migrate `WindowVisualTransform.swift`, `CompositorAnimationLoop.swift`, and `LiveWindowManager.swift` from the broken `.absolute` semantics (which forces $tx = -origin.x, ty = -origin.y$) to `.relativeToFrame` ($tx = \Delta x, ty = \Delta y$), ensuring the nominal resting transform is strictly `CGAffineTransform.identity`. Update and realign all unit tests (such as `WindowVisualTransformTests.swift` and `AnimatedLayoutCommitTests.swift`) that previously asserted inverted coordinates.

### R2. Layout Transition Pipeline Refactoring (Zero Snap-and-Reverse)
Replace the 4-stage snap-and-reverse pipeline in `LiveWindowManager.swift` and `CompositorAnimationLoop.swift`. During animations, keep the physical window frame steady while driving visual translation and scaling purely via `SLSTransactionSetWindowTransform`. Upon spring settling, atomically commit final physical bounds (`setLockedBounds` / `OmniBridge_MoveWindowWithGroup`) and restore the transform to `.identity` in a single atomic transaction.

### R3. DisplayLink Concurrency & Deadlock Elimination
Eliminate the cyclic lock-inversion deadlock between `LiveWindowManager.lock` and `CompositorAnimationLoop.lock`. Ensure 120Hz animation frames render without lock contention, thread starvation, or dropped frames (e.g., via `@MainActor` coordination or lockless snapshotting of geometry providers).

### R4. Focus Border Window Anchoring & Natural Gesture Motion
Fix `CompositorAnimationLoop.swift` so that the active focus border window correctly follows the window's visual coordinates without flying away to `(0, 0)`. Align multi-touch trackpad gesture handling so horizontal swipe deltas displace the ribbon and workspaces forward in 1:1 sync with user fingers.

*(Note: Sizing / Zero-AX issue #3 is explicitly skipped per user instructions.)*

## Acceptance Criteria

### Geometric & Mathematical Correctness
- [ ] Nominal resting transform for windows at rest is strictly `CGAffineTransform.identity`.
- [ ] During window opening, closing, and tiling transitions, windows interpolate smoothly forward toward their target bounds with zero snaps to `(0, 0)` or backwards slides.
- [ ] Focus border window remains continuously centered and anchored around the target window throughout animations.
- [ ] Trackpad gesture swipes displace the Niri ribbon and workspaces in the natural finger direction.

### Concurrency & Thread Safety
- [ ] Zero deadlocks between `LiveWindowManager.lock` and `CompositorAnimationLoop.lock` under concurrent window creation, destruction, and rapid display link ticks.
- [ ] Animation ticks execute without frame-dropping lock contention.

### Quality & Strict Concurrency Verification
- [ ] `swift build` and `swift build -c release` compile with 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).
- [ ] 100% test pass rate across all unit and integration test suites with `swift test`.

## 2026-09-23T14:00:09Z

Use a very large team of agents. Implement OmniBlack's missing components and critical path to achieve True Hyprland/niri compositor parity on macOS 27.2 (26B5091g, arm64e) as a privileged client leveraging Universal Ownership (`com.apple.private.skylight.universal-owner`), utilizing Ghidra analysis of private frameworks, docs, and strict API hierarchy constraints.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Reference Materials
- [AGENTS.md](file:///Users/barut/OmniBlack/AGENTS.md) — API Selection Hierarchy (Restricted > Private > Public), External Compositor Boundary, Swift 6 Concurrency, Zero Stub Policy.
- [COMPONENT_PARITY_MAP.md](file:///Users/barut/OmniBlack/docs/COMPONENT_PARITY_MAP.md) — 12-domain parity mapping across macOS, Hyprland, and niri.
- [analysis/](file:///Users/barut/OmniBlack/analysis) — Ghidra automation scripts, Mach-O and dyld shared cache extraction scripts.
- OmniBlack Master Component Report & Critical Path specifications.
- Existing Test Baseline: 904 tests across 93 test suites in `OmniCoreTests`. Resolve pre-existing failures (26 issues in M3 challenger exit physics / reentrancy) and ensure green suite status.

## Requirements

### R1. Push Event Stream & IPC Architecture
Implement a high-throughput, asynchronous push event stream over the control socket (Unix domain socket / socket2) backed by `SLSRegisterConnectionNotifyProc` and `WindowServerEventObserver`. Upon client connection, the server must emit a full compositor state snapshot (displays, spaces, windows, focus, geometry), followed by atomic delta events for window creation, destruction, focus changes, geometry updates, space shifts, display reconfigurations, and config error notifications.

### R2. Window-Specific Raise & Target Activation
Implement precise window activation and raising by chaining `SLPSSetFrontProcessWithOptions` with `SLPSPostEventRecordTo(&psn, ...)` synthetic window-activated and window-raise event records. Ensure that focusing a specific window within a multi-window application activates and raises that specific target window without raising or reordering sibling windows.

### R3. Symbolic-Hotkey & Native Compositor Disarm
Enumerate and disarm conflicting native Mission Control and window-management hotkeys via `SLSGetSymbolicHotKeyValuesAndStates` and `SLSSetSymbolicHotKeyEnabled(false)` (with deterministic restoration on shutdown). Detect native macOS 27 tile spaces via `SLSSpaceGetType` and disarm native edge-drag tiling through `com.apple.WindowManager` defaults.

### R4. Event Tap Extension & Chord Engine
Expand the private `SLSEventTapCreate` mask to capture `keyUp` and `flagsChanged` events. Implement release, repeat, and long-press bindings, modifier tracking, multi-key chord dispatch, and event suppression for intercepted keystrokes, preventing swallowed events from reaching client applications.

### R5. Multi-Monitor Display Persistence & Arrangement
Implement display identity matching across reconnects (keyed by UUID and EDID make/model/serial) and persist per-output layouts using `CGXSaveDisplayConfiguration` and `CGXRestoreDisplayConfiguration`. Drive multi-monitor arrangement via restricted `SLSBeginDisplayConfiguration`, `SLSConfigureDisplayOrigin`, and `SLSCompleteDisplayConfiguration`.

### R6. Hardware Window Snapshotting & Visual Ghosting
Replace legacy public image capture with `SLSHWCaptureWindowListInRect` / `SLSCaptureWindowsContentsToRectWithOptions` writing to an owned `IOSurfaceRef`. Support close-on-quit ghost animations, resize transitions, and live Overview thumbnail generation.

### R7. Shell Surfaces, Exclusive Struts & Layer Abstraction
Generalize the layer-shell abstraction with per-side exclusive zones fed by `SLSGetDisplayMenubarHeight` and declared layer surfaces, publishing OmniBlack's reserved screen real estate to the system via `SLSSetDockRectWithReason`.

### R8. Server-Side Focus-Follows-Mouse & Pointer Warp
Integrate server-side mouse focus tracking via `SLSSetMouseFocusWindow` and `SLSTakeMouseFocusTracking` (`mouse-focus-thief` entitlement). Implement instant cursor warping on focus change via `SLSWarpCursorPosition`.

### R9. Power, Idle, and Session Management
Implement session lock delegation via loginwindow `SACLockScreenImmediate:` with `com.apple.screenIsLocked/Unlocked` state tracking; idle detection via `SLSSecondsSinceLastInputEvent`; keep-awake assertions via `IOPMAssertionCreateWithName`; DPMS via `DisplayServicesSetPowerMode` / `SLSDisplayManagerRequestDisplaysIdle`; and bindable sleep via `IOPMSleepSystem`.

### R10. Effect Parity & Server-Side Shading
Apply `SLSTransactionSetWindowCornerRadius`, `SLSTransactionSetWindowContentBlurRadius`, `SLSSetWindowShadowAndRimParameters`, and `SLSSetWindowListBrightness` within atomic `SLSTransaction` batches. Probe foreign-window ownership contracts at runtime with fallback to overlay rims.

### R11. Architecture, Strict Concurrency & Zero Stub Policy
All Swift code must comply with Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) with zero warnings and zero errors. Production paths (`Sources/`) must contain functional implementations adhering strictly to the API hierarchy (Restricted > Private > Public) and external compositor boundaries (no code injection).

## Acceptance Criteria

### Automated Compilation & Test Verification
- [ ] `swift build` and `swift build -c release` succeed with 0 warnings and 0 errors under Swift 6 strict concurrency.
- [ ] `swift test` passes 100% of existing and newly added unit and integration tests.
- [ ] Zero stub policies verified: no dummy `KERN_SUCCESS` or no-op returns exist in `Sources/`.

### IPC & Push Stream
- [ ] IPC subscriber connection immediately receives a valid JSON state dump of all active displays, workspaces, and windows.
- [ ] Performing a window move or focus transition emits real-time delta event payloads to active subscribers.

### Window Raise & Key Activation
- [ ] Activating window B of a process possessing windows A and B raises window B to key position while window A remains at its previous z-order.
- [ ] Conflicting Mission Control symbolic hotkeys (e.g., Ctrl-Up, Ctrl-arrows) are disarmed during execution and restored upon clean termination.

### Input & Display
- [ ] Reconnecting a known display UUID automatically restores saved layout arrangements without manual intervention.
- [ ] Multi-key chords and release-triggered keybinds execute registered actions without leaking intercepted keys to focused applications.

### Surface & Visuals
- [ ] Window close animations render a visual ghost frame backed by hardware IOSurface capture without stalling the main runloop.
- [ ] Exclusive struts dynamically resize usable tiling bounds when layer-shell surfaces or menu bars change dimensions.

## 2026-09-26T03:15:59Z

Fully reverse engineer the macOS WindowManager subsystems (WindowManager.framework, SkyLight.framework, WindowServer, and Dock.app Mach interfaces) using Ghidra, lldb, and binary inspection tools, expanding existing OmniBlack reverse-engineering documentation and producing complete protocol specifications, MIG definitions, and clean-room architectural documentation so OmniBlack can reimplement, own, and enhance native macOS window management.

Working directory: /Users/barut/OmniBlack/docs
Integrity mode: development

## Requirements

### R1. Existing Documentation Audit & Delta Expansion
Audit existing reverse engineering documentation in `docs/` (`docs/01_windowserver/`, `docs/02_mach_ipc/`, `docs/macosspacesrev/`, and `docs/COMPONENT_PARITY_MAP.md`). Expand and update these existing documents directly with newly uncovered symbols, structures, and behaviors rather than recreating duplicate files.

### R2. Subsystem Disassembly & Symbol Recovery (WindowManager & SkyLight)
Analyze target macOS binaries (`/System/Library/PrivateFrameworks/WindowManager.framework`, `/System/Library/PrivateFrameworks/SkyLight.framework`, and `/System/Library/CoreServices/Dock.app`), extracting entry points, private SPIs, Objective-C/Swift class hierarchies, Stage Manager internals, and required entitlements (`com.apple.private.*`). Establish a dedicated documentation module for WindowManager.framework (`docs/05_windowmanager/`).

### R3. Mach IPC, MIG Routine & Wire Protocol Specification
Reverse engineer the inter-process communication mechanisms, specifically `com.apple.dock.server` MIG routines, Mach message IDs, message payload structs, port handshakes, and `SLSTransaction` batching protocols that govern window spaces, staging, and surface presentation, expanding `docs/02_mach_ipc/`.

### R4. Compilable Interface Headers & Type Definitions
Produce modular, compilable C headers and Swift bridging definitions for the discovered private/restricted functions, Mach message formats, and data structures in `Sources/OmniBridge/include/` and `docs/` so they can be consumed directly by OmniBlack.

### R5. Clean-Room Architectural Blueprint & Re-implementation Guide
Document the subsystem architecture, component lifecycle, IPC flow diagrams, and error-handling semantics, providing an actionable roadmap for OmniBlack to replicate window management capabilities strictly from an external compositor boundary without application-process injection.

## Acceptance Criteria

### Coverage & Analysis
- [ ] Existing documentation in `docs/01_windowserver` and `docs/02_mach_ipc` is audited and updated with missing symbols, structs, and transaction flows.
- [ ] New comprehensive documentation for `WindowManager.framework` (Stage Manager) is created in `docs/05_windowmanager/`.
- [ ] Analysis covers `WindowManager.framework`, `SkyLight.framework`, and `Dock.app` (`com.apple.dock.server`).
- [ ] MIG routine IDs, Mach message structures, and subsystem entitlements are cataloged with field offsets and types.

### Code & Specification Quality
- [ ] Discovered SPI prototypes and Mach structs are exported into standalone C/Swift interface files (e.g. in `Sources/OmniBridge/include/` or interface headers).
- [ ] Generated C headers compile cleanly without syntax errors (`clang -fsyntax-only`).
- [ ] Generated Swift definitions validate cleanly (`swiftc -typecheck`).

### Architecture & Re-implementation Deliverables
- [ ] Comprehensive architectural guides, sequence diagrams, and transaction lifecycle documentation are integrated into `docs/`.
- [ ] Clean-room implementation instructions conform to OmniBlack's Restricted/Private API priority hierarchy and external compositor boundary.

## 2026-09-27T18:23:07Z

Reverse engineer macOS Stage Manager and Mission Control subsystems across Dock.app, WindowManager.framework, WindowManagement.framework, and SkyLight.framework using Ghidra and binary analysis tools, producing comprehensive technical documentation, SPI signatures, Mach IPC protocols, and internal state machine specifications reconciled directly into `docs/03_mission_control/` and `docs/05_windowmanager/`.

Working directory: /Users/barut/OmniBlack
Integrity mode: development

## Requirements

### R1. Stage Manager Reverse Engineering & Deep Documentation
- Reverse engineer Stage Manager internals within `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`, `/System/Library/PrivateFrameworks/WindowManager.framework`, and related frameworks using Ghidra, class dumps, and symbol analysis.
- Document the end-to-end spatial layout model, inactive strip management, window grouping and staging state machines, thumbnail pile generation/projection, auto-hide thresholds, and safe area strut negotiation.
- Document all Mach IPC interactions, notification center bindings, and CGS/SLS window ordering transactions involved in staging and group switching.

### R2. Mission Control & Expose Reverse Engineering & Deep Documentation
- Reverse engineer Mission Control, Spaces, and Expose subsystems within `Dock.app` (`WVExpose`, `FluidGestureController`), `WindowManager.framework` (`ExposeCoordinator`), and `SkyLight.framework`.
- Document the complete gesture ingestion pipeline, non-interactive vs. interactive tracking dynamics, damped harmonic oscillator physics, boundary rubber-banding, velocity handoff ($C^0/C^1$ continuity), and Spaces bar transition mechanics.
- Identify and document private CGS/SLS APIs, Mach message IDs (including `com.apple.dock.server` MIG routines), and display transition transactions.

### R3. Header Reconstruction & Documentation Reconcilement
- Reconcile, audit, and deepen the existing files in `docs/03_mission_control/` and `docs/05_windowmanager/`, eliminating speculative placeholders and replacing them with verified ground-truth data.
- Produce reconstructed private Objective-C/Swift interfaces, C function prototypes, and Mach message structures for all identified SPIs.
- Provide Ghidra decompilation notes, key algorithm flowcharts/state charts, and cross-reference tables between symbols and binary offsets.

## Acceptance Criteria

### Ground-Truth Binary Symbol Verification
- [ ] Every documented Objective-C class, Swift type, selector, CGS/SLS function, and Mach message ID is verified against macOS system binaries (`Dock.app`, `WindowManager.framework`, `SkyLight.framework`, or dyld shared cache) via `nm`, `otool`, `jtool2`, or Ghidra.
- [ ] Binary paths, frameworks, and architecture targets (arm64/arm64e) are documented for all analyzed routines.

### Technical Completeness & Precision
- [ ] `docs/05_windowmanager/04_STAGE_MANAGER_INTERNALS.md` and related documents in `docs/05_windowmanager/` cover the complete Stage Manager state transitions, staging algorithms, strip placement logic, and IPC protocols.
- [ ] `docs/03_mission_control/SPECIFICATION.md` and related documents in `docs/03_mission_control/` cover the complete Mission Control event pipeline, spring constants, gesture progression formulas, and Mach message dispatch IDs.
- [ ] Reconstructed SPI headers and data structures use exact argument types, calling conventions, and return types.

### Documentation Quality & Guideline Compliance
- [ ] All documentation strictly adheres to OmniBlack API Selection Hierarchy (Restricted SPI > Private API > Public API) and External Compositor Boundary principles.
- [ ] All Markdown files are syntactically valid, with structured diagrams, tables, and zero unverified placeholders.

## 2026-09-27T19:16:43Z

CRITICAL INSTRUCTION FROM USER: Stop all testing, live window/compositor probing, and test execution immediately. Do NOT run any live probes, do NOT run swift test, and do NOT interact with WindowServer or live windows. Wrap up and conclude immediately based on the already written documentation in docs/03_mission_control and docs/05_windowmanager.



