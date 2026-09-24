# OmniBlack

> **The Standalone macOS Tiling Window Manager & Universal Owner Desktop Shell**  
> *(The Hyprland of macOS)*

OmniBlack is an ultra-high-performance, standalone macOS tiling window manager and desktop shell engineered from first principles for a SIP-disabled and relaxed AMFI (`amfi_get_out_of_my_way=1`) environment. 

Unlike traditional macOS window managers (such as yabai or AeroSpace) that operate on top of Apple's windowing environment and require Mach task code injection (`yabai-sa`) into `Dock.app`, **OmniBlack completely unloads `Dock.app` and assumes the role of the primary `Universal Owner` recognized directly by `WindowServer`**.

---

## Key Highlights

- **Zero Process Injection**: No `mach_vm_write`, no dylib injection into Apple binaries. OmniBlack runs as an independent, standalone daemon (`omniblackd`) with genuine WindowServer universal ownership.
- **Mach IPC Dummy Responder**: Seamlessly absorbs all 52 MIG routines on `com.apple.dock.server` (MsgIDs 96500–96551), giving user applications (AppKit, Finder, etc.) full immunity from hangs or crashes when Dock is disabled.
- **120Hz ProMotion GPU Compositor**: Atomic window mutations via private `SLSTransaction*` APIs, synchronizing layout updates to display vblank without screen tearing.
- **macOS 27.2 Hardware Touch & Obscuration Trust**: Direct-touch corner resize hit-testing via `_SLSTransactionSetWindowTouchCornerResizeRegion` (`kPkgCornerTouchResizeRegion`, Opcode `0x8E`) and atomic obscuration trust management via `_SLSTransactionSetWindowTrustedForObscuring` (Opcode `0x8C`).
- **Zero Public API Policy & Cleansed SPI Copies**: Complete elimination of public `CGWindowListCopyWindowInfo` in favor of high-throughput `SLSWindowQuery` and cleansed description copies (`_SLSWindowDescriptionDictionaryCreateCleansedCopy` / `_SLSWindowDescriptionArrayCreateCleansedCopy`).
- **Hyprland-Style Damped Spring Physics**: Full analytical second-order harmonic oscillator with zero-discontinuity ($C^0 / C^1$) velocity handoffs.
- **Modern System Gesture Engine**: Trackpad and touch handling using `WindowManager.SystemGestureContext` and customizable touch hotzones (`tilingTouchHotzonePadding`, `hotEdgeSpaceSwitchTouchPadding`, `missionControlTopZoneTouchPadding`).
- **Zero-Lag Hardware Green Borders**: Renders borders directly inside CoreAnimation compositing hardware using private `CALayer.rimColor`, eliminating the latency of external overlay windows.
- **Native Obsidian Desktop Shell**: Complete desktop wallpaper surface at `kCGDesktopWindowLevel`, replacing Apple's wallpaper and desktop management subsystems.
- **Swift 6 & Complete Strict Concurrency**: Compiled under `.swiftLanguageMode(.v6)` with `-strict-concurrency=complete`, `-O`, and `-whole-module-optimization`.

---

## 4-Layer System Architecture

```
┌────────────────────────────────────────────────────────────────────────┐
│                              OmniBlack                                 │
├────────────────────────────────────────────────────────────────────────┤
│ Layer 4: Hardware UI & Obsidian Desktop Shell                          │
│   • CALayer.rimColor Hardware Borders (Zero Lag, Native Composited)    │
│   • Desktop Wallpaper Surface (kCGDesktopWindowLevel, Multi-Display)   │
│   • Obscuration Trust Marking (SLSTransactionSetWindowTrustedForObscuring)
│   • Zero-Public-API Window Querying via Cleansed Description Copies    │
├────────────────────────────────────────────────────────────────────────┤
│ Layer 3: Hyprland Spring Physics & System Gesture Engine               │
│   • 2nd-Order Damped Harmonic Oscillator (m x'' + c x' + k x = 0)      │
│   • C0/C1 Velocity Continuity Handoff (Zero Discontinuity on Drag/Snap)│
│   • SystemGestureContext & Hotzone Padding (WindowManager.framework)   │
│   • Mission Control Reverse-Engineered Curves & Bézier Tables          │
├────────────────────────────────────────────────────────────────────────┤
│ Layer 2: SLSTransaction 120Hz GPU Compositor Engine                    │
│   • Atomic Window Transforms (SLSTransactionSetWindowTransform / 3D)   │
│   • Direct-Touch Corner Resize Region (Opcode 0x8E, kPkgCornerTouch...)│
│   • Obscuration Trust (Opcode 0x8C), Z-Ordering, Window Alpha & Levels │
│   • Display Spaces & VBlank Synchronous Frame Commit                   │
├────────────────────────────────────────────────────────────────────────┤
│ Layer 1: Mach IPC Dummy Responder (com.apple.dock.server)              │
│   • 52 Mach MIG Routines (MsgIDs 96500 to 96551) Handled Gracefully    │
│   • Routine 96519 (GetRectAndOrientation) -> Full Screen Usable Area   │
│   • HideUntilCheckIn: true Mach Registration Lifecycle Handling        │
│   • Complete System Immunity When Dock.app is Permanently Unloaded     │
└────────────────────────────────────────────────────────────────────────┘
                                   │
                     WindowServer & SkyLight.framework
```

---

### Layer 1: Mach IPC Dummy Responder (`com.apple.dock.server`)

When Apple's `Dock.app` is unloaded from `launchd`, user applications (including AppKit `NSApplication`, Finder, and third-party tools) continue attempting to contact the bootstrap service `com.apple.dock.server`. Without an active Mach responder listening on that port, applications block indefinitely or terminate on IPC failure.

OmniBlack solves this by running a high-throughput Mach message demultiplexer (`OmniBridge_StartDockMachServer`) checking into `com.apple.dock.server`:
- **52 MIG Routines Cataloged & Absorbed**: Implements routines 96500 through 96551 (tile bounces, preference queries, window labels, minimization requests, process bitmaps).
- **Routine 96519 (`GetRectAndOrientation`)**: Responds with `CGRectZero`, orientation `bottom`, and pinning `middle`. When AppKit queries available desktop margins, it detects no Dock reservation and extends windows across the full display area.
- **Launchd Bootstrap Lifecycle**: Handles `HideUntilCheckIn: true` endpoints (`com.apple.dock.server`, `com.apple.dock.spaces`, `com.apple.dock.fullscreen`), guaranteeing seamless check-in during daemon boot and crash recovery.
- **Graceful Status Returns**: Returns `NDR_record` with `KERN_SUCCESS` (0) for all standard commands, maintaining total system stability.

Detailed reverse engineering catalogs:
- [`docs/02_mach_ipc/mach_ipc_catalog.md`](docs/02_mach_ipc/mach_ipc_catalog.md)
- [`docs/02_mach_ipc/dock_analysis.md`](docs/02_mach_ipc/dock_analysis.md)

---

### Layer 2: `SLSTransaction` 120Hz GPU Compositor Engine

Window transformations in OmniBlack are submitted directly to WindowServer via opaque `SLSTransaction` buffers:
- **Zero-Tear Batching**: Manipulations (`SLSTransactionSetWindowTransform`, `SLSTransactionOrderWindow`, `SLSTransactionSetWindowAlpha`) are queued inside an internal 16KB transaction buffer and committed in a single atomic display cycle (`SLSTransactionCommit`).
- **macOS 27.2 Additions**:
  - `SLSTransactionSetWindowTouchCornerResizeRegion` (Opcode `0x8E`): Injects `kPkgCornerTouchResizeRegion` into CGXWindow and triggers `_PKGEventsWindowRegionsDidChange` for hardware-accelerated direct-touch corner resize hit-testing.
  - `SLSTransactionSetWindowTrustedForObscuring` (Opcode `0x8C`): Atomically sets window obscuration trust bit for overlay surfaces and borders.
  - `SLSTransactionSetWindowTransform3D`: Hardware 3D matrix transformation pipeline (`CATransform3D`).
- **ARM64 Register ABI Compliance**: Uses `withUnsafePointer` passing `const CGAffineTransform *` in register `x4`, preventing register truncation and crashes.
- **PAC Trap Avoidance**: Bypasses `SLSWindowQuerySetValue` (which causes `SIGBUS 138` via `blraa x9, x8` at VA `0x182B14CC4` on unauthenticated shared cache pointers) by utilizing raw iterator loops over `SLSWindowQueryRun`.
- **Swift 6 Linear Ownership**: Wrapped in `WindowTransactionContext: ~Copyable`, guaranteeing transactions cannot be duplicated, leaked, or partially executed.

Detailed API specifications:
- [`docs/01_windowserver/skylight_api_catalog.md`](docs/01_windowserver/skylight_api_catalog.md)
- [`docs/01_windowserver/skylight_transaction_architecture.md`](docs/01_windowserver/skylight_transaction_architecture.md)
- [`docs/01_windowserver/windowserver_true_entitlement_re.md`](docs/01_windowserver/windowserver_true_entitlement_re.md)

---

### Layer 3: Hyprland-Style Damped Spring Physics & Gesture Engine

Window movements and layout transitions follow physical spring trajectories:
- **Second-Order Damped Oscillator**:
  $$\ddot{x} + 2\zeta\omega_n\dot{x} + \omega_n^2(x - x_{\text{target}}) = 0$$
- **Preset Configurations**:
  - `hyprlandSnappy`: $\zeta = 0.82$, $\omega_n = 34.0$ rad/s (snappy, slight signature bounce).
  - `criticallyDamped`: $\zeta = 1.0$, $\omega_n = 28.0$ rad/s (instantaneous settling, zero overshoot).
  - `missionControl`: Exact reverse-engineered Apple curve ($\zeta = 1.0$, $T = 0.25$s).
- **$C^0 / C^1$ Continuity Solver**: When a moving window is retargeted or released from drag, the existing velocity vector $\mathbf{v}_0$ is injected into the new spring initial conditions:
  $$c_1 = x_0 - x_{\text{target}}, \quad c_2 = v_0 + \omega_n c_1$$
  No sudden velocity jumps or animation stuttering.
- **SystemGestureContext & Touch Hotzones**: Replaced legacy `TimeScheduler` with `WindowManager.SystemGestureContext` in `makeGesture(context:)`. Integrated `SystemGesturePreferencesController` with configurable edge padding (`tilingTouchHotzonePadding`, `hotEdgeSpaceSwitchTouchPadding`, `missionControlTopZoneTouchPadding`).

Detailed mathematical derivations:
- [`docs/03_mission_control/SPECIFICATION.md`](docs/03_mission_control/SPECIFICATION.md)
- [`Sources/OmniCore/PhysicsEngine.swift`](file:///Users/barut/OmniBlack/Sources/OmniCore/PhysicsEngine.swift)
- [`Sources/OmniCore/MultiTouchGestureEngine.swift`](file:///Users/barut/OmniBlack/Sources/OmniCore/MultiTouchGestureEngine.swift)

---

### Layer 4: Hardware UI & Obsidian Desktop Shell

- **Native `CALayer.rimColor` Borders**:
  - Leverages private CoreAnimation properties: `layer.rimColor`, `layer.rimWidth`, `layer.rimOpacity`, and asymmetric `layer.cornerRadii` (`CACornerRadii`).
  - Marked `isTrustedForObscuring = true` via `SLSTransactionSetWindowTrustedForObscuring`.
  - Composited directly in hardware alongside window surfaces with zero lag.
  - Dynamically verified via `omniwm_layer_border_available()`.
- **Obsidian Desktop Shell**:
  - Fullscreen window surface placed at `kCGDesktopWindowLevel`.
  - Configured with `.canJoinAllSpaces`, `.stationary`, `.ignoresCycle`, and obscuration trust.
  - Provides a pure dark gradient background replacing Apple's wallpaper manager.
- **Zero Public API Status Bar**:
  - Window title tracking powered by `OmniBridge_CopyFrontWindowNameForPID` backed by private `SLSWindowQuery` and cleansed description copies (`_SLSWindowDescriptionArrayCreateCleansedCopy`), completely avoiding `CGWindowListCopyWindowInfo`.

Detailed layer documentation:
- [`docs/04_hardware_borders/OmniWMLayerCorners.h`](docs/04_hardware_borders/OmniWMLayerCorners.h)

---

## Permanent Dock Unloading Strategy

Apple's `Dock.app` runs as a user launchd agent under `gui/<UID>/com.apple.Dock.agent`. Because only one process can register as the Universal Owner and bind `com.apple.dock.server`, `Dock.app` must be permanently unloaded:

```bash
# Unload Dock for current GUI session:
./scripts/dock_unload.sh unload

# Permanently disable Dock in launchd (persists across reboots):
./scripts/dock_unload.sh disable

# To restore Apple's original Dock.app at any time:
./scripts/dock_unload.sh restore

# Check status:
./scripts/dock_unload.sh status
```

---

## Environment Setup (SIP Disabled + AMFI Relaxed)

To run as the Universal Owner without kernel SIGKILL:

1. **Disable System Integrity Protection**:
   - Reboot into Recovery Mode (Hold Power button on Apple Silicon, or Cmd+R on Intel).
   - Launch Terminal:
     ```bash
     csrutil disable
     ```
2. **Relax AMFI Enforcement**:
   - In macOS Terminal, configure the boot argument:
     ```bash
     sudo nvram boot-args="amfi_get_out_of_my_way=1"
     ```
   - Reboot into macOS.
3. **Verify Host Environment**:
   ```bash
   ./scripts/sign_entitled_poc.sh --skip-isolation
   .build/out/Products/Release/omniblackd --check-env
   ```

---

## Ghidra Reverse Engineering Tooling

The [`analysis/`](analysis/) directory contains automation for decompiling and analyzing macOS 27 display server frameworks and binaries:

- **Dock.app Analyzer**:
  ```bash
  ./analysis/run_ghidra_dock_analysis.sh [output_dir]
  ```
- **Generic Framework Analyzer** (SkyLight, WindowManager, CoreGraphics):
  ```bash
  ./analysis/analyze_binary.sh /System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight
  ```

---

## Building & Verification

OmniBlack builds cleanly with the Swift 6 compiler:

```bash
# Compile debug build:
swift build

# Compile optimized release build (-O, -whole-module-optimization):
swift build -c release

# Run the complete test suite:
swift test

# Build and codesign entitled daemon:
./scripts/sign_entitled_poc.sh
```
