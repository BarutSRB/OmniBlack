# Project: OmniBlack Standalone Tiling Window Manager & Shell

## Architecture
OmniBlack runs as a high-performance, standalone macOS tiling window manager and Dock replacement:
1. **Layer 1: Mach IPC & Universal Ownership (`OmniBridge` + `MachDockServer`)**
   - Implements native Mach server checking in as `com.apple.dock.server`.
   - Real deserialization and dispatch for MIG routines 96501 (bounce), 96507/96508 (minimize), 96509 (restore), 96519 (rect), 96547/96548 (wallpaper/desktop).
   - High-throughput non-blocking `os_log` logging and lockless atomic counters.
2. **Layer 2: Multi-Touch Hardware Ingestion (`OmniBridge` + `MultiTouchGestureEngine`)**
   - Dynamic runtime binding to `/System/Library/PrivateFrameworks/MultitouchSupport.framework` (`MTDeviceCreateDefault`, `MTRegisterContactFrameCallbackWithRefcon`, `MTDeviceStart`, `MTDeviceStop`).
   - Native C contact frame parsing into touch centroids, deltas, and velocities.
   - Routing: 3-finger horizontal swipes -> `WorkspaceSwipeCoordinator`; 3/4-finger vertical swipes -> `OverviewLayoutEngine`.
3. **Layer 3: Tiling Core & Live Window Management (`OmniCore` + `omniblackd`)**
   - Dynamic enumeration of active windows via `CGWindowListCopyWindowInfo` with 6-layer filter matrix.
   - Reactive event loop (`NSWorkspace` + `AXObserver` + SkyLight display changes).
   - `DwindleLayoutEngine` binary space partitioning with Fibonacci spiral solver.
   - Atomic 120Hz VBlank commits via `SLSTransactionSetWindowLockedBounds` and `HyprlandPhysicsEngine` springs.
4. **Layer 4: Mission Control Overview Grid (`OmniCore` + `omniblackd`)**
   - Connected to live window inventory across spaces.
   - Unoccluded aspect-ratio-preserving grid layout with dual-rate spring dynamics.
   - Interactive window selection (click, return, gesture release) restoring focus in WindowServer.
5. **Layer 5: Supervisor & Fault Resilience (`omniblack-watchdog` + `WatchdogSupervisor`)**
   - Process monitoring with exponential backoff ($1\text{s} \to 2\text{s} \to 4\text{s} \to 8\text{s}$ capped at maxDelay).
   - Dead-name Mach port notification deallocation.
   - 3-tier Apple `Dock.app` fallback restoration.

---

## Feature Inventory
| # | Feature | Description | Milestone | Source |
|---|---------|-------------|-----------|--------|
| 1 | MIG 96501 BounceAppTile Dispatch | Parse bundle ID and bounce op; invoke callback | M1 | ORIGINAL_REQUEST §R2 |
| 2 | MIG 96507/96508 Minimize Dispatch | Deserialize complex OOL title/wids payload; invoke tiling minimize | M1 | ORIGINAL_REQUEST §R2 |
| 3 | MIG 96509 Restore Dispatch | Parse target wid, order, op; invoke tiling restore | M1 | ORIGINAL_REQUEST §R2 |
| 4 | MIG 96547/96548 Desktop Configuration | Handle Get/Set desktop image path via DesktopShellManager | M1 | ORIGINAL_REQUEST §R2 |
| 5 | Non-Blocking MIG Request Logging | Fast os_log logging + atomic telemetry counters | M1 | ORIGINAL_REQUEST §R2 |
| 6 | MultitouchSupport Dynamic Loader | Runtime dlopen/dlsym for private MultitouchSupport.framework | M2 | ORIGINAL_REQUEST §R3 |
| 7 | C Touch Listener & Trampoline | OmniTouchListener with refcon streaming contact frames | M2 | ORIGINAL_REQUEST §R3 |
| 8 | Swift Hardware Touch Ingestion | HardwareTouchListener feeding MultiTouchGestureEngine | M2 | ORIGINAL_REQUEST §R3 |
| 9 | Multi-Touch Gesture Routing | 3-finger horizontal to workspace, 3/4-finger vertical to overview | M2 | ORIGINAL_REQUEST §R3 |
| 10 | Watchdog Exponential Backoff | 1s -> 2s -> 4s -> 8s capped restart backoff in Task.sleep | M3 | ORIGINAL_REQUEST §R5 |
| 11 | Mach Port Dead-Name Deallocation | Deallocate dead names and cleanup bootstrap on abnormal exit | M3 | ORIGINAL_REQUEST §R5 |
| 12 | Live Window Enumeration & 6-Layer Filter | CGWindowListCopyWindowInfo discovery with layer/alpha/PID filtering | M4 | ORIGINAL_REQUEST §R1 |
| 13 | Reactive Window Event Stream | NSWorkspace + AXObserver + display reconfig event loop | M4 | ORIGINAL_REQUEST §R1 |
| 14 | Daemon Dwindle Layout Engine Wiring | Integrate DwindleLayoutEngine & DwindleTree into omniblackd | M4 | ORIGINAL_REQUEST §R1 |
| 15 | Atomic SLSTransaction Compositor Batching | Batch locked bounds updates with PhysicsEngine at 120Hz | M4 | ORIGINAL_REQUEST §R1 |
| 16 | Production Overview Live Windows | Wire OverviewLayoutEngine to live managed windows across spaces | M5 | ORIGINAL_REQUEST §R4 |
| 17 | Interactive Overview Window Selection | Click/gesture-release hit-testing, window focus & un-overview | M5 | ORIGINAL_REQUEST §R4 |
| 18 | Swift 6 Strict Concurrency & Release Build | 0 warnings under .swiftLanguageMode(.v6), swift build -c release | M6 | ORIGINAL_REQUEST §R6 |
| 19 | 100% Test Pass Rate & Zero Stubs Verification| Complete unit, integration, and forensic audit verification | M6 | ORIGINAL_REQUEST §R6 |

---

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| M1 | Mach IPC Real Handlers & Demux Logging | OmniBridge.c, OmniBridge.h, MachDockServer.swift (R2) | None | DONE |
| M2 | Live Multi-Touch Trackpad Event Ingestion | OmniBridge.c, OmniBridge.h, HardwareTouchListener.swift, MultiTouchGestureEngine.swift (R3) | None | DONE |
| M3 | Watchdog Exponential Backoff & Dead-Name Resilience | WatchdogSupervisor.swift, OmniBridge.c (R5) | None | DONE |
| M4 | Daemon Tiling Loop & Live Window Management | DwindleLayoutEngine.swift, omniblackd/main.swift, WindowManagement (R1) | M1 | DONE |
| M5 | Production Mission Control Overview Integration | OverviewLayoutEngine.swift, omniblackd/main.swift (R4) | M2, M4 | DONE |
| M6 | Strict Concurrency, E2E Test Suite & Release Verification | Full codebase, Package.swift, Tests/, release binary (R6) | M1, M2, M3, M4, M5 | DONE |

---

## Interface Contracts

### OmniBridge ↔ MachDockServer (M1)
- `typedef void (*OmniMIGBounceCallback)(const char *bundleID, int32_t op, void *userData);`
- `typedef void (*OmniMIGMinimizeCallback)(uint32_t wid, const char *title, int32_t txId, void *userData);`
- `typedef void (*OmniMIGRestoreCallback)(uint32_t wid, uint32_t orderWid, int32_t op, int32_t txId, void *userData);`
- `typedef const char* (*OmniMIGGetDesktopCallback)(uint32_t displayId, const char *spaceUUID, void *userData);`
- `typedef void (*OmniMIGSetDesktopCallback)(uint32_t displayId, const char *spaceUUID, const char *path, void *userData);`
- `void OmniBridge_SetMIGCallbacks(const OmniMIGCallbacks *callbacks, void *userData);`

### OmniBridge ↔ HardwareTouchListener (M2)
- `typedef void (*OmniTouchFrameCallback)(const OmniTouchContact *contacts, int32_t count, double timestamp, int32_t frame, void *userData);`
- `void* OmniBridge_CreateTouchListener(OmniTouchFrameCallback callback, void *userData);`
- `bool OmniBridge_StartTouchListener(void *listener);`
- `bool OmniBridge_StopTouchListener(void *listener);`
- `void OmniBridge_DestroyTouchListener(void *listener);`

### Live Window Ingestion ↔ DwindleLayoutEngine (M4)
- `func ingestWindowDiscovered(wid: CGWindowID, bounds: CGRect, pid: pid_t, workspaceID: Int)`
- `func ingestWindowDestroyed(wid: CGWindowID, workspaceID: Int)`
- `func ingestWindowFocused(wid: CGWindowID, workspaceID: Int)`
- `func ingestDisplayBoundsChanged(workspaceID: Int, displayID: CGDirectDisplayID, newBounds: CGRect)`

### OverviewLayoutEngine ↔ omniblackd Window Selection (M5)
- `func selectWindow(at point: CGPoint) -> CGWindowID?`
- `func activateSelectedWindow(wid: CGWindowID)`

---

## Code Layout
- `Sources/OmniBridge/`: Low-level C / Objective-C runtime bridge, dynamic loaders, Mach server, MultitouchSupport loader.
- `Sources/OmniCore/`: Swift 6 core models, math engines, layout solvers, gesture state machines, supervisor.
- `Sources/OmniUI/`: Hardware composited borders, status bar, desktop wallpaper windows.
- `Sources/omniblackd/`: Main window manager daemon executable entrypoint.
- `Sources/omniblack-watchdog/`: Standalone supervisor and recovery executable.
- `Tests/OmniCoreTests/`: Unit and integration test suites.
- `scripts/`: Build, codesign, installer, and recovery scripts.
