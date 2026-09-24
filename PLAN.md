# OmniBlack Implementation & Development Plan

This document outlines the authoritative roadmap, architectural milestones, and verification criteria for **OmniBlack**, the standalone macOS tiling window manager and desktop shell.

---

## Architecture Overview

OmniBlack operates as a native replacement for Apple's `Dock.app` under a SIP-disabled / relaxed AMFI (`amfi_get_out_of_my_way=1`) environment:

```
┌────────────────────────────────────────────────────────────────────────┐
│                              OmniBlack                                 │
├────────────────────────────────────────────────────────────────────────┤
│ Layer 4: Hardware UI & Obsidian Desktop Shell                          │
│   • CALayer.rimColor Native Composited Borders                         │
│   • Desktop Wallpaper Surface (kCGDesktopWindowLevel)                  │
│   • Status Bar & Workspace Indicators                                  │
├────────────────────────────────────────────────────────────────────────┤
│ Layer 3: Hyprland-Style Spring Physics Engine                          │
│   • 2nd-Order Harmonic Oscillator (x, y, w, h)                         │
│   • C0 / C1 Velocity Continuity Handoff                                │
│   • Mission Control Reverse-Engineered Curves                          │
├────────────────────────────────────────────────────────────────────────┤
│ Layer 2: SLSTransaction 120Hz GPU Compositor Engine                    │
│   • Atomic Window Transforms & Z-Ordering                              │
│   • Display Spaces & VBlank Synchronous Frame Commit                   │
├────────────────────────────────────────────────────────────────────────┤
│ Layer 1: Mach IPC Dummy Responder (com.apple.dock.server)              │
│   • 52 MIG Routines (MsgIDs 96500 to 96551) Handled Gracefully         │
│   • Full Screen Margin Reporting (Routine 96519)                       │
│   • System Stability & Immunity Without Apple Dock.app                 │
└────────────────────────────────────────────────────────────────────────┘
```

---

## Phase Breakdown & Milestones

### Phase 0: Groundwork & Architecture Scaffolding `[COMPLETED]`
- [x] Create directory structure at `/Users/barut/OmniBlack`.
- [x] Transfer and organize all reverse-engineering documentation:
  - `docs/01_windowserver/`: SkyLight catalogs, unentitled APIs, Universal Owner guides.
  - `docs/02_mach_ipc/`: 52 MIG routines catalog, spaces architecture, system daemon audit.
  - `docs/03_mission_control/`: Reverse-engineered Mission Control physics specification and math curves.
  - `docs/04_hardware_borders/`: `CALayer.rimColor` native header and runtime bridge.
- [x] Configure Ghidra headless reverse-engineering tools in `analysis/`.
- [x] Scaffold Swift 6 package with strict concurrency (`Package.swift`):
  - `OmniBridge`: C / Obj-C runtime bridge, SLS dynamic loaders, Mach dummy server.
  - `OmniCore`: Models, WindowServer connection, Authenticator, Transactions, Spaces, SIP status, Spring physics.
  - `OmniUI`: Hardware border windows and desktop wallpaper shell.
  - `omniblackd`: Standalone daemon entrypoint with CLI options.
- [x] Implement initial test suite with Swift Testing (`swift test`).
- [x] Verify release compilation with `-O` and `-whole-module-optimization`.

---

### Phase 1: Universal Ownership & Mach IPC Immunity `[COMPLETED]`
**Objective**: Guarantee that when `Dock.app` is permanently unloaded, no application hangs, crashes, or suffers window layout anomalies.

#### Tasks:
1. **Mach Port Check-in**:
   - [x] Verify `bootstrap_check_in` for `com.apple.dock.server` when Apple's Dock is disabled.
   - [x] Expand `OmniBridge_DockMachDemux` to log incoming MIG routine IDs for monitoring.
   - [x] Implement handlers for:
     - `96501` (`BounceAppTile`): Return success.
     - `96507` / `96508` (`MinimizeWindowWithTitle`): Trigger OmniBlack tiling minimize action.
     - `96509` (`RestoreWindowWithOrder`): Restore tiled window.
     - `96519` (`GetRectAndOrientation`): Return `CGRectZero` to maximize usable screen real estate.
     - `96547` / `96548` (`Get/SetDesktopForDisplayAndSpace`): Delegate to OmniBlack wallpaper manager.
2. **Watchdog & Fail-Safe Recovery**:
   - [x] Implement a crash handler / watchdog process (`omniblack-watchdog`) that monitors `omniblackd`.
   - [x] If `omniblackd` terminates abnormally, the watchdog immediately restores Apple's `Dock.app` (`./scripts/dock_unload.sh restore`) to ensure user never loses display control.
   - [x] Provide auto-restart budget with exponential backoff and dead-name port recovery.

---

### Phase 2: Atomic GPU Compositor & Tiling Layout Engine `[COMPLETED]`
**Objective**: Build a lightning-fast tiling engine (BSP, Master-Stack, and Dwindle) that updates window positions with zero tearing using `SLSTransaction`.

#### Tasks:
1. **Tiling Layout Core (`OmniCore`)**:
   - [x] Implement `DwindleTree` / `BinarySpacePartitionTree` (BSP) with configurable split ratios and Fibonacci spiral solver.
   - [x] Implement spatial directional navigation and neighbor traversal (`moveInDirection`).
   - [x] Implement floating window exclusions (system dialogs, preferences, utility palettes).
2. **Atomic Compositor Batching**:
   - [x] Ingest window tree recalculations and generate atomic transactions (`applyLayout`).
   - [x] Dispatch via `WindowTransactionContext.setLockedBounds` and `HyprlandPhysicsEngine`.
   - [x] Support smooth animated resize during tile insertions, removals, and split ratio adjustments.

---

### Phase 3: Hyprland-Style Physical Dynamics & Gestures `[COMPLETED]`
**Objective**: Deliver fluid, tactile window animations with Apple's reverse-engineered Mission Control curves and Hyprland spring feel.

#### Tasks:
1. **Multi-Touch Trackpad Ingestion**:
   - [x] Intercept multi-touch raw trackpad events (`MultitouchSupport.framework` / SkyLight gesture taps).
   - [x] Route 3-finger / 4-finger vertical swipe gestures to Mission Control overview mode.
   - [x] Route 3-finger horizontal swipe gestures to workspace switching.
2. **Zero-Discontinuity Velocity Handoff**:
   - [x] Validate continuous $C^0/C^1$ velocity handoff when user releases a flick gesture or snaps a window.
   - [x] Ensure initial release velocity $\mathbf{v}_0$ propagates smoothly into the spring trajectory.
3. **Interactive Overview Grid**:
   - [x] Layout all managed windows into an overview grid using Mission Control damping ratio $\zeta = 1.0$.
   - [x] Dual-rate spring settling: Spaces Bar collapses $2\times$ faster ($T_{\text{response}} = 0.125\text{s}$) than windows ($0.25\text{s}$).
   - [x] 120Hz / VBlank `CompositorAnimationLoop` driver using `CVDisplayLink` and atomic `SLSTransaction` batching.

---

### Phase 4: Hardware UI, Obsidian Shell & Status Bar `[COMPLETED]`
**Objective**: Create the visual shell for OmniBlack without external dependencies.

#### Tasks:
1. **Native `CALayer.rimColor` Borders**:
   - [x] Bind active window focus listener to `HardwareBorderWindow` & `HardwareBorderManager`.
   - [x] Position border window perfectly matching target window frame via `CGSAddWindowToWindowMovementGroup`.
   - [x] Color transitions on focus change (emerald green `#33D17A` for focused, dark slate `#1E1E2E` for unfocused).
2. **Minimalist Status Bar (`OmniUI/StatusBarWindow`)**:
   - [x] Lightweight status bar anchored at `kCGStatusWindowLevel` at the top of the primary screen.
   - [x] Displays active workspace index (1..10), window titles/apps, CPU/RAM stats, clock, and battery.
3. **Multi-Display Desktop Wallpaper**:
   - [x] Instantiate `DesktopShellWindow` across all connected displays (`NSScreen.screens`) at `kCGDesktopWindowLevel`.
   - [x] Listen for display reconnection notifications (`NSApplication.didChangeScreenParametersNotification`) in `DesktopShellManager`.

---

### Phase 5: Verification, Production Hardening & Packaging `[COMPLETED]`
**Objective**: Comprehensive end-to-end testing, error handling, and deployment tooling.

#### Tasks:
1. **End-to-End Test Suite**:
   - [x] Integration tests verifying `SLSTransaction` batching, space switching, and window ordering (`Tests/OmniCoreTests/Phase5IntegrationTests.swift`).
   - [x] Stress testing Mach IPC dummy responder under rapid burst (>200,000 requests/sec achieved, 10,000 req burst in 0.048s).
   - [x] Concurrent multi-threaded Mach IPC RPC validation (4 parallel workers, 10,000 req total in 0.029s).
2. **Watchdog Supervisor & Recovery**:
   - [x] Standalone resilient supervisor executable (`omniblack-watchdog`).
   - [x] Subcommand and CLI flag in primary daemon (`omniblackd --watchdog` / `omniblackd watchdog`).
   - [x] Automatic crash detection, dead-name port deallocation, and multi-tier Apple Dock restoration fallback.
3. **Codesigning & Installer Script**:
   - [x] Automated build and codesigning script (`scripts/build_and_sign.sh`) compiling with `-O`, applying `entitlements.plist`, and validating signature and entitlements.
   - [x] Production installer script (`scripts/install.sh`) deploying to `/usr/local/bin` and `/usr/local/share/omniblack/`.
4. **Swift 6 Strict Concurrency Standards**:
   - [x] Enforced `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete` with 0 warnings.
   - [x] 100% test pass rate (94 tests across 5 suites passing in ~0.22s).

---

### Phase 6: macOS 27.2 SkyLight & WindowManager Reverse Engineering Integration `[COMPLETED]`
**Objective**: Integrate macOS 27.2 reverse-engineering discoveries into OmniBridge and OmniCore, replacing legacy public APIs with restricted/private SPIs and hardening against dyld PAC/ABI traps.

#### Tasks:
1. **SkyLight Transaction Opcodes & 3D Pipelines**:
   - [x] Implement `SLSTransactionSetWindowTrustedForObscuring` (Opcode `0x8C`) for atomic obscuration trust management.
   - [x] Implement `SLSTransactionSetWindowTouchCornerResizeRegion` (Opcode `0x8E`) attaching `kPkgCornerTouchResizeRegion` and triggering `_PKGEventsWindowRegionsDidChange`.
   - [x] Implement `SLSTransactionSetWindowTransform3D` (3 arguments: `txn`, `wid`, `CATransform3D *`).
   - [x] Audit ARM64 calling conventions and return types: resolved `void` return convention (`retab` with uninitialized `w0`) for opcodes 0x8C/0x8E/3D in wrappers returning `kCGErrorSuccess`.
2. **Zero-Public-API Mandate & Cleansed Descriptions**:
   - [x] Completely eliminate `CGWindowListCopyWindowInfo` from `StatusBarWindow` in favor of `OmniBridge_CopyFrontWindowNameForPID`.
   - [x] Implement dynamic symbol resolution with fallbacks for cleansed description copies (`_SLSWindowDescriptionDictionaryCreateCleansedCopy` / `_SLSWindowDescriptionCreateCleansedCopyStrippingRestrictedValues`, `_SLSWindowDescriptionArrayCreateCleansedCopy` / `_SLSWindowDescriptionArrayCreateCleansedCopyStrippingDefaultUncapturable`).
   - [x] Add dynamic bindings for legacy cursor and touch region SPIs: `_SLSCopyLegacyCursorData`, `_SLSGetCornerTouchResizeRegionLegacy`, `_SLSLegacyCursorDataTransformLayerToISpace`.
3. **PAC Trap Avoidance & ABI Hardening**:
   - [x] Catalog PAC trap in `SLSWindowQuerySetValue` (`blraa x9, x8` at VA `0x182B14CC4` causing `SIGBUS 138` on unauthenticated shared cache pointers). Guard query engine by using raw iterator loops over `SLSWindowQueryRun`.
   - [x] Fix space argument trap in `SLSCopyWindowsWithOptionsAndTags`: pass empty `CFArrayRef` when spaces is `NULL` to prevent `SIGSEGV` in `array_call_as_integer_list`.
4. **WindowManager.framework & Touch Engine Modernization**:
   - [x] Deprecate `TimeScheduler` in favor of `WindowManager.SystemGestureContext` in `MultiTouchGestureEngine.makeGesture(context:)`.
   - [x] Integrate `GestureConfig` supporting `tilingTouchHotzonePadding`, `hotEdgeSpaceSwitchTouchPadding`, `missionControlTopZoneTouchPadding`, and `gestureHysteresis`.
   - [x] Integrate `SystemGesturePreferencesController` with boundary hit-testing.
5. **Verification & Testing**:
   - [x] Add `Tests/OmniCoreTests/MacOS27NewFindingsTests.swift` covering transaction mutations, cleansed copies, TOML configuration round-trip, and gesture context routing.
   - [x] Validate 100% test pass across all test suites under Swift 6 strict concurrency.

---

## Quick Reference Commands

```bash
# Build debug
swift build

# Build release
swift build -c release

# Run full test suite (94 tests)
swift test

# Build & codesign entitled release binaries (omniblackd + omniblack-watchdog)
./scripts/build_and_sign.sh --release "-"

# Build, codesign & install in one step
./scripts/build_and_sign.sh --release "-" --install

# Install system-wide to /usr/local/bin
./scripts/install.sh

# Run environment check
omniblackd --check-env

# Launch under resilient watchdog supervision
omniblack-watchdog -- --status-bar --desktop-shell

# Dock unloading / management
./scripts/dock_unload.sh status
./scripts/dock_unload.sh unload
./scripts/dock_unload.sh restore
```
