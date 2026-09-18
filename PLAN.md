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

### Phase 1: Universal Ownership & Mach IPC Immunity `[IN PROGRESS]`
**Objective**: Guarantee that when `Dock.app` is permanently unloaded, no application hangs, crashes, or suffers window layout anomalies.

#### Tasks:
1. **Mach Port Check-in**:
   - Verify `bootstrap_check_in` for `com.apple.dock.server` when Apple's Dock is disabled.
   - Expand `OmniBridge_DockMachDemux` to log incoming MIG routine IDs for monitoring.
   - Implement handlers for:
     - `96501` (`BounceAppTile`): Return success.
     - `96507` / `96508` (`MinimizeWindowWithTitle`): Trigger OmniBlack tiling minimize action.
     - `96509` (`RestoreWindowWithOrder`): Restore tiled window.
     - `96519` (`GetRectAndOrientation`): Return `CGRectZero` to maximize usable screen real estate.
     - `96547` / `96548` (`Get/SetDesktopForDisplayAndSpace`): Delegate to OmniBlack wallpaper manager.
2. **Watchdog & Fail-Safe Recovery**:
   - Implement a crash handler / watchdog process (`omniblack-watchdog`) that monitors `omniblackd`.
   - If `omniblackd` terminates abnormally, the watchdog immediately restores Apple's `Dock.app` (`./scripts/dock_unload.sh restore`) to ensure user never loses display control.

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

### Phase 5: Verification, Production Hardening & Packaging
**Objective**: Comprehensive end-to-end testing, error handling, and deployment tooling.

#### Tasks:
1. **End-to-End Test Suite**:
   - Integration tests verifying `SLSTransaction` batching, space switching, and window ordering.
   - Stress testing Mach IPC dummy responder under 10,000 requests/sec.
2. **Codesigning & Installer Script**:
   - Automate building release binaries and signing with `entitlements.plist`.
   - Create installation script deploying to `/usr/local/bin` or `~/Applications`.

---

## Quick Reference Commands

```bash
# Build debug
swift build

# Build release
swift build -c release

# Run tests
swift test

# Build & codesign entitled binary
./scripts/sign_entitled_poc.sh --skip-isolation

# Run environment check
.build/out/Products/Release/omniblackd --check-env

# Dock unloading / management
./scripts/dock_unload.sh status
./scripts/dock_unload.sh unload
./scripts/dock_unload.sh restore
```
