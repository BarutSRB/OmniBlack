# macOS WindowManager Subsystem & Architecture

## Executive Summary

On modern macOS (macOS 13 Ventura through macOS 15 Sequoia and macOS 27), Apple has decoupled window management from legacy monolithic shells (`Dock.app`) into an orchestrated, multi-daemon distributed architecture. Window management is divided across distinct execution domains:

1. **`WindowServer` (Compositor Tier, PID 414 / 621)**: Display compositor running under UID 88 (`_windowserver`). Manages physical framebuffers, GPU present queues, master spatial scene graph, hardware vblank synchronization, and atomic `SLSTransaction` batching (MIG Subsystems 30000–30647).
2. **`SkyLight.framework` (Compositor SPI Tier)**: Private framework providing CoreGraphics System (CGS) and SkyLight Services (SLS) C/Objective-C primitives, including `SLSSpaceWindowManager`, `SLSWindowManagerSpace`, and atomic transaction encoders.
3. **`WindowManagement.framework` (Core Transaction & Model Tier)**: Foundational Objective-C framework that models client window state (`_WMWindow`), stage geometries (`WMStage`), atomic transaction actions (`WMWindowTransactionAction`, 31 discrete action types), tiling state (`_WMWindowTilingState`), spring animation parameters (`_WMSpringAnimationSettings`), and window shadow physics (`_WMWindowShadowProperties`).
4. **`WindowManager.app` (Authoritative Layout Engine Tier, PID 636)**: A dedicated 13.4 MB system daemon located at `/System/Library/CoreServices/WindowManager.app` running as launchd agent `com.apple.WindowManager.agent`. It acts as the master coordinator for Stage Manager, Native Window Tiling, and Spaces Bar. It hosts the BoardServices domain `com.apple.windowmanager` and Mach service `com.apple.windowmanager.server`.
5. **`Dock.app` & `WindowManager.framework` (Shell Presentation Tier, PID 646)**: UI presentation shell (`Dock.app`) and modern Swift 6 coordination framework (`WindowManager.framework`). `Dock.app` coordinates Mission Control (`ExposeCoordinator`), Stage Manager thumbnail strips, desktop peeking (`WindowManagerDesktopPeekMonitor`), and space swaps.

This module provides exhaustive, publication-grade reverse-engineering documentation, decompiled interfaces, wire protocol definitions, and clean-room implementation blueprints for the entire macOS WindowManager subsystem.

---

## Component Boundaries & Tripartite Daemon Topology

```
┌────────────────────────────────────────────────────────────────────────┐
│                              User Clients                              │
│   (AppKit Applications / Catalyst / Terminals / Third-Party Windows)   │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │ BoardServices ("com.apple.windowmanager")
                                    │ Mach Service: "com.apple.windowmanager.server"
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│         WindowManager Daemon (/System/Library/CoreServices/WM.app)     │
│  Launchd Agent: com.apple.WindowManager.agent (PID 636)                │
│                                                                        │
│  ┌───────────────────────┐  ┌────────────────────────────────────────┐ │
│  │ WorkspaceModelCtrl    │  │ WorkspaceLayoutController              │ │
│  │ - Displays, Spaces    │  │ - StageManagerSpaceComponent           │ │
│  │ - KeyWindows, Procs   │  │ - StageManagerStripStageComponent      │ │
│  │ - PersistentIDs       │  │ - WindowTilingRootModifier             │ │
│  │ - SeedDeferralManager │  │ - SpacesBarInteractionHandler          │ │
│  └───────────────────────┘  └────────────────────────────────────────┘ │
└───────────────────────┬───────────────────────────────▲────────────────┘
                        │                               │
                        │ SLSTransaction                │ XPC: "com.apple.dock.spaces"
                        │ SLSSpaceWindowManager         │ WindowManager.shared
                        ▼                               ▼
┌───────────────────────────────────────┐   ┌────────────────────────────┐
│              WindowServer             │   │          Dock.app          │
│ (/System/Library/PrivateFrameworks/   │   │ (/System/Library/          │
│  SkyLight.framework/Resources/WS)     │   │  CoreServices/Dock.app)    │
│  PID 414 / 621 (UID 88 _windowserver) │   │  PID 646 (Console User)    │
│                                       │   │                            │
│ - Compositor / Framebuffer Pipeline   │   │ - ExposeCoordinator        │
│ - CGSConnectionID / SLSWindowID       │   │ - Strip Rendering          │
│ - Hardware Display Transforms         │   │ - com.apple.dock.server    │
│ - kCGStatusWindowLevel / Menubars     │   │ - Universal Owner          │
└───────────────────────────────────────┘   └────────────────────────────┘
```

---

## Inter-Process Communication Matrix

| Interface / Channel | Mechanism | Source | Destination | Privilege / Entitlement | Purpose |
|---|---|---|---|---|---|
| `com.apple.windowmanager.server` | Mach / BoardServices | Client / Dock | WindowManager.app | `com.apple.private.windowmanager` | Primary layout control, Stage Manager RPC, native tiling |
| `com.apple.windowmanager.external`| Mach / XPC | Client | WindowManager.app | `com.apple.private.windowmanager` | External tiling and window arrangement SPI |
| `com.apple.windowmanager.dragserver`| Mach / XPC | Client | WindowManager.app | `com.apple.private.dock.spaces` | Interactive window dragging and snap previews |
| `com.apple.dock.server` | Mach MIG (96500..96551) | AppKit / Cocoa | Dock.app | `com.apple.private.dock.server` | Legacy shell IPC, dock tiles, badges, preferences, minimization |
| `com.apple.dock.spaces` | NSXPCConnection | WindowManager.app | Dock.app | `com.apple.private.dock.spaces` | Mission control deltas, space switching, display spaces |
| `com.apple.dock.fullscreen` | NSXPCConnection | WindowManager.app | Dock.app | `com.apple.private.dock.spaces` | Fullscreen transitions, split-view tile spaces |
| `SLSTransaction` | Mach MIG 30429/30430 | WM.app / Dock | WindowServer | `com.apple.private.skylight.universal-owner` (bit 25)<br>`com.apple.private.skylight.windowmanager` (bit 26) | Atomic batching of window geometry, space assignments, transforms |
| `SLSSpaceWindowManager` | SkyLight C/ObjC SPI | WindowManager.app | WindowServer | `com.apple.private.skylight.windowmanager` | Master space window manager registration & disconnect (magic `0x776d`) |

---

## OmniBlack Architectural Alignment

OmniBlack follows two non-negotiable architectural mandates:

### 1. API Selection Hierarchy
1. **Restricted API (Most Preferred — 1st Choice)**:
   Entitlement-gated system calls, restricted Mach bootstrap check-ins (`com.apple.dock.server`, `com.apple.windowmanager.server`), SIP-protected interfaces, restricted MIG routines, and private entitlement-backed services.
2. **Private API (Second Best — 2nd Choice)**:
   Private frameworks and undocumented SPIs (`SkyLight.framework` CGS/SLS symbols, `WindowManagement.framework`, `WindowManager.framework`, `MultitouchSupport.framework`) loaded dynamically or via bridging headers **only when** no restricted API exists.
3. **Public API (Last Resort — Fully Avoid)**:
   Public AppKit/Cocoa, standard CoreGraphics (`CGWindowList*`), and Accessibility (`AXUIElement*`) are the least preferred and **fully avoided** in core window management paths.

### 2. External Compositor Boundary
OmniBlack strictly operates outside managed application processes. It uses **no per-application injection, resident client agents, method swizzling, or application memory patching**. All window transformations, z-ordering, tiling geometries, and workspace migrations are driven out-of-process via `SLSTransaction` and authoritative Mach/XPC protocols.

---

## Documentation Module Index

This documentation suite is organized into 9 focused specifications:

1. **[01_SUBSYSTEM_ARCHITECTURE.md](./01_SUBSYSTEM_ARCHITECTURE.md)**: Tripartite daemon topology (`WindowManager.app` PID 636, `Dock.app` PID 646, `WindowServer` PID 414), ECS architecture (`WindowManagerAgent`, 16 ValueComponents, 12 TransitionModifiers), BoardServices domain `com.apple.windowmanager`, `AdminXPCListener`, lifecycle policies, and watchdog fault recovery.
2. **[02_WINDOWMANAGEMENT_FRAMEWORK.md](./02_WINDOWMANAGEMENT_FRAMEWORK.md)**: Objective-C transactional wire models: all 31 `WMWindowTransactionAction` enums, all 21 `WMWindowPropertySnapshot._validProperties` bitmask flags, `_WMSpringAnimationSettings`, 20-property `_WMWindowShadowProperties` multi-tier rim model, and `WMXPCInterface` wire protocols.
3. **[03_WINDOWMANAGER_FRAMEWORK.md](./03_WINDOWMANAGER_FRAMEWORK.md)**: Swift 6 interface: `WindowManager.shared`, `WindowManagerSpringBehavior` ($T_{\text{pos}} = 0.380\,\text{s}$, $T_{\text{alpha}} = 0.300\,\text{s}$, $\zeta = 1.000$), `SystemGestureManager`, `ExposeCoordinator`, complete `AgentXPCProxyServerInterface` (53 methods), and `AgentXPCProxyClientInterface` (12 callbacks).
4. **[04_STAGE_MANAGER_INTERNALS.md](./04_STAGE_MANAGER_INTERNALS.md)**: Exhaustive Stage Manager reverse engineering: Entity-Component-System (ECS) pipeline, spatial partitioning, 3D perspective piles ($d = 1200\,\text{pt}$, $\theta = -18.5^{\circ}$, $S \in [0.16, 0.24]$, $\Delta x = 12\,\text{pt}$, $\Delta y = -8\,\text{pt}$, opcode 0x88), ground-truth fluid spring parameters, 20-property rim/shadow model (`_WMWindowShadowProperties`), trackpad pressure SPIs (`_SLSEventRecordGetStagePressure`, offsets `+0x08`, `+0x88`, `+0xa4`, `+0xa8`), auto-hide $<48\,\text{pt}$ proximity hysteresis, and safe area strut negotiation matrix.
5. **[05_NATIVE_TILING_ENGINE.md](./05_NATIVE_TILING_ENGINE.md)**: macOS 15 native window tiling: all 21 discrete cases of `WMWindowTilingPosition`, runtime class `WindowManager.WindowManagerXPCTilingPositionRequest`, asynchronous entry point `-[AgentXPCProxyServerInterface xpcTileWindow:completion:]` via `com.apple.windowmanager.external`, and keyboard shortcuts.
6. **[06_SKYLIGHT_COMPOSITOR_BRIDGE.md](./06_SKYLIGHT_COMPOSITOR_BRIDGE.md)**: Compositor interface: `SLSSpaceWindowManager`, `SLSDisconnectWindowManager` (magic `0x776d`), and `SLSEventRecordGetStagePressure` (event 29 subtype 32 offset `0xa8`).
7. **[07_ENTITLEMENTS_AND_SECURITY.md](./07_ENTITLEMENTS_AND_SECURITY.md)**: Complete entitlement catalog (`com.apple.private.skylight.windowmanager`, `com.apple.private.dock.spaces`, `com.apple.private.windowmanager`, `com.apple.private.skylight.universal-owner`), and connection flag bits 25 and 26.
8. **[08_CLEAN_ROOM_BLUEPRINT.md](./08_CLEAN_ROOM_BLUEPRINT.md)**: Production Swift 6 actor-based clean-room architecture for OmniBlack: external compositor actor, stage coordinator, tiling engine, and atomic transaction batcher.
9. **[09_DESKTOP_SHELL_STRUTS_SPEC.md](./09_DESKTOP_SHELL_STRUTS_SPEC.md)**: Desktop shell layer struts: dynamic menu bar and camera notch reservations (`SLSGetDisplayMenubarHeight`), Apple Dock strut publication (`SLSSetDockRectWithReason`), 4-edge layer shell model, and Stage Manager safe area strut negotiation matrix.
