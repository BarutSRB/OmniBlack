# macOS WindowManager Subsystem Architecture

## 1. Executive Summary & Evolution

Historically (from Mac OS X 10.5 Leopard through macOS 12 Monterey), window management on macOS was anchored monolithically inside **`Dock.app`**. Dock managed spaces, Exposé, Mission Control, window minimization, and application launch tracking via legacy Mach interfaces (`com.apple.dock.server`, MIG Subsystem 96500).

Beginning in macOS 13 Ventura and finalized in macOS 15 Sequoia (macOS 27), Apple fundamentally re-architected this topology into a **Tripartite Daemon Subsystem**:
- **Compositor Engine (`WindowServer`)**: Low-level hardware framebuffers, Metal presentation, and atomic window state mutation (`SLSTransaction`).
- **Layout Server (`WindowManager.app`)**: An out-of-process layout authority responsible for Stage Manager window grouping, strip allocation, macOS 15 native window tiling, and spatial calculations.
- **Presentation Shell (`Dock.app`)**: High-level desktop UI shell responsible for rendering dock tiles, Mission Control spaces bar, Stage Manager preview strips, and user interaction.

This separation prevents AppKit layout calculations and complex window tiling mathematics from blocking the real-time compositor or degrading the responsiveness of the system dock.

---

## 2. Tripartite Daemon Topology

```
+----------------------------------------------------------------------------------------------------+
|                                    Display Compositor Domain                                       |
|  WindowServer (PID 414 / 621, UID 88 / GID 88 _windowserver)                                        |
|  Owns: Display scanout, hardware framebuffers, GPU present queues, master spatial scene graph,     |
|        atomic SLSTransaction engine, raw HID event tap pipeline.                                   |
+----------------------------------------------------------------------------------------------------+
       ▲                                              ▲                                      ▲
       │ Mach MIG 30000..30647                        │ Mach MIG 32000..32073                │
       │ (SLSTransaction, Spaces, Levels)             │ (Connection, Event Taps, Hotkeys)    │
       ▼                                              ▼                                      ▼
+--------------------------------------------------------------------+   +---------------------------+
|                     Shell & Workspace Coordinator                  |   |   Stage Manager Engine    |
|  Dock.app (PID 646, Console User Session UID 501)                  |   |  WindowManager.app (PID 636)|
|  Owns: com.apple.dock.server (MIG 96500..96551),                   |◄-►|  Owns:                    |
|        com.apple.dock.spaces (XPC),                                |   |   com.apple.windowmanager |
|        com.apple.dock.fullscreen (XPC 20 opcodes),                 |   |   .server / .external     |
|        DisplaySpaces & SpaceSwitcher (Physics & Gestures).         |   |   AgentXPCProxy / AdminXPC|
+--------------------------------------------------------------------+   +---------------------------+
       ▲                                                                                     ▲
       │ Mach IPC / XPC RPCs                                                                │
       ▼                                                                                     ▼
+----------------------------------------------------------------------------------------------------+
|                                      Managed Applications & Shell                                  |
|  AppKit / Metal Client Processes                                                                   |
|  OmniBlack External Compositor (Strictly outside managed application process space)                |
+----------------------------------------------------------------------------------------------------+
```

### 2.1 Process Identity & Security Boundaries

| Attribute | `WindowServer` | `WindowManager.app` | `Dock.app` |
|---|---|---|---|
| **Binary Path** | `/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer` | `/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager` | `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` |
| **Typical PID** | 414 (or 621 depending on boot session) | 636 | 646 |
| **Execution Domain**| LaunchDaemon (System Context) | LaunchAgent (User Session) | LaunchAgent (User Session) |
| **User ID (UID)** | `88` (`_windowserver`) | `501` (Active Console User) | `501` (Active Console User) |
| **Group ID (GID)**| `88` (`_windowserver`) | `20` (`staff`) | `20` (`staff`) |
| **Binary Size** | 204 KB (stub) + 48 MB dyld image | 13,437,712 bytes (13.4 MB arm64e) | 7,653,360 bytes (7.6 MB arm64e) |
| **Primary Frameworks** | `SkyLight.framework`, `IOKit`, `IOSurface`, `Metal` | `WindowManager.framework`, `WindowManagement.framework`, `SkyLight.framework` | `WindowManager.framework`, `SkyLight.framework`, `AppKit` |
| **WindowServer Connection Flag** | Local Host / Kernel | Bit 26 (`0x04000000`) (`windowmanager`) | Bit 25 (`0x02000000`) (`universal-owner`) |

---

## 3. Process Lifecycle & Launchd Configuration

### 3.1 `WindowManager.app` Launchd Agent
The launchd agent definition resides in `/System/Library/LaunchAgents/com.apple.WindowManager.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.apple.WindowManager.agent</string>
    <key>ProgramArguments</key>
    <array>
        <string>/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager</string>
    </array>
    <key>MachServices</key>
    <dict>
        <key>com.apple.windowmanager.server</key>
        <dict>
            <key>HideUntilCheckIn</key>
            <true/>
        </dict>
        <key>com.apple.windowmanager.external</key>
        <dict>
            <key>HideUntilCheckIn</key>
            <true/>
        </dict>
        <key>com.apple.windowmanager.dragserver</key>
        <dict>
            <key>HideUntilCheckIn</key>
            <true/>
        </dict>
    </dict>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>ProcessType</key>
    <string>Adaptive</string>
</dict>
</plist>
```

### 3.2 `HideUntilCheckIn` Launch Semantics
All three Mach endpoints (`com.apple.windowmanager.server`, `com.apple.windowmanager.external`, `com.apple.windowmanager.dragserver`) are configured with `HideUntilCheckIn: true`.
1. Before `WindowManager.app` initializes its listeners, launchd will intercept lookup requests (`bootstrap_look_up`) and return `BOOTSTRAP_UNKNOWN_SERVICE` (1100) or queue the request.
2. During initialization, `WindowManager.app` calls `bootstrap_check_in()` on each service name, transferring the allocated receive rights into its run loop.
3. Upon check-in, launchd broadcasts a distributed notification with name:
   `user.uid.<uid>.com.apple.windowmanager.server.launch`
   notifying client applications and `Dock.app` that the layout server is operational.

---

## 4. Internal Subsystems & ECS Architecture of `WindowManager.app`

Binary disassembly and reflection string extraction (`__TEXT,__swift5_reflstr`, 12,580 records) of `/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager` (`WindowManagerAgent`, arm64e) reveals that Stage Manager and spatial layout are architected as an **Entity-Component-System (ECS)** conforming to `LayoutComponent`, `ModifierComponent`, and `ValueComponent` protocols.

```
┌────────────────────────────────────────────────────────────────────────┐
│                        WindowManager.AppDelegate                       │
├───────────────────────────────────┬────────────────────────────────────┤
│       WorkspaceModelController    │     WorkspaceLayoutController      │
├───────────────────────────────────┼────────────────────────────────────┤
│ • Displays & Spaces Registry      │ • ECS Spatial Component Engine     │
│ • Key & Main Window Tracking      │ • 16 ValueComponents               │
│ • Client Process Table (PSN/PID)  │ • 12 TransitionModifiers           │
│ • Persistent Window Identifiers   │ • WindowTilingRootModifier         │
│ • SeedDeferralManager             │ • RemoteTransitionCoordinator      │
├───────────────────────────────────┴────────────────────────────────────┤
│                           AdminXPCListener                             │
│ • Mach Service: "com.apple.windowmanager.server"                       │
│ • Protocol: AgentXPCProxyServerInterface (53 methods)                  │
│ • Client Callback: AgentXPCProxyClientInterface (12 methods)          │
└────────────────────────────────────────────────────────────────────────┘
```

### 4.1 `WorkspaceModelController`
The central state repository for all managed windows across all active spaces and displays:
- **Display & Space Model**: Maintains the live list of `CGDirectDisplayID`s and their associated Space UUIDs.
- **Key & Main Window State**: Tracks which client application owns key/main status, resolving focus conflicts when switching Stage Manager sets.
- **Persistent Identifiers**: Maps transient server `CGSWindowID`s to persistent application-defined string tokens across reboots and workspace restorations.
- **Process Serial Number (PSN) Registry**: Maps Mach message audit trailers to Carbon `ProcessSerialNumber` records for AppKit compatibility.

### 4.2 `WorkspaceLayoutController` & ECS Pipeline
The active layout engine executing spatial transforms and geometry updates via an ECS pipeline:

#### 16 Core ValueComponents
1. **`StageManagerSpaceComponent`**: Master per-space Stage Manager container; holds display bindings and active stage boundaries.
2. **`StageManagerWindowSetModelComponent`**: Tracks window sets, user groupings, intra-app vs. cross-app clusters, and persistent IDs.
3. **`StageManagerStageStripAssignmentComponent`**: Evaluates partition assignment: on-stage canvas vs. inactive strip.
4. **`StageManagerStripComponent`**: Controls strip frame, alignment (`LeftStrip` vs. `RightStrip`), and pile slots.
5. **`StageManagerPileComponent`**: Individual thumbnail pile entity owning window thumbnails and app icons.
6. **`StageManagerPileWindowLayoutComponent`**: Calculates 2D thumbnail aspect-ratio fitting and nominal bounds.
7. **`StageManagerPileStackedWindowLayoutComponent`**: Computes 3D stacking coordinates ($\Delta x = 12\,\text{pt}$, $\Delta y = -8\,\text{pt}$, scale decay $S \cdot 0.94$).
8. **`StageManagerPileExposeWindowLayoutComponent`**: Calculates expanded inline App Exposé grid layouts within strip piles.
9. **`StageManagerPileAppIconLayoutComponent`**: Determines application badge and icon layout beneath thumbnail piles.
10. **`StageManagerPilePerspectiveDistanceComponent`**: Holds 3D camera distance ($d = 1200\,\text{pt}$), eye skew, and perspective projection parameters.
11. **`StageManagerAutoHideComponent`**: Tracks window-to-edge proximity ($< 48\,\text{pt}$), auto-hide hysteresis, and gesture suppression timers.
12. **`StageManagerAvailableFrameComponent`**: Strut negotiation: display bounds minus menu bar, notch, and Dock insets (`SLSSetDockRectWithReason`).
13. **`StageManagerDesktopModeComponent`**: Manages Show Desktop / desktop reveal interactions.
14. **`StageManagerMiniaturizedWindowsComponent`**: Tracks minimized window sets collapsed into the Dock or strip.
15. **`StageNudgeComponent`**: Applies physical nudge offsets to active on-stage windows when the strip expands.
16. **`StageManagerRowCountComponent`**: Computes dynamic pile slot count ($N \in [1, 6]$) as a function of usable height.

#### 12 Ballistic TransitionModifiers
- **`StageManagerStripStageTransitionModifier`**: Ballistic fluid swap ($T = 0.380\,\text{s}$, $\zeta = 1.000$) between stage and strip.
- **`StageManagerStripPeekTransitionModifier`**: Interactive edge peek tracking real-time scrub and pressure ($P \in [0.0, 1.0]$).
- **`StageManagerAutoHideTransitionModifier`**: Slides strip off-screen when an on-stage window encroaches within $48\,\text{pt}$.
- **`StageManagerInlineAppExposeTransitionModifier`**: Expands a multi-window pile into an inline Exposé grid within the strip.
- **`StageManagerMiniaturizeWindowTransitionModifier`**: Collapses a dismissed window into its corresponding strip thumbnail pile.
- **`StageManagerOnStageWindowDragModifier`**: Coordinates window repositioning and boundary repulsion on the active stage.
- **`StageManagerStripStageWindowDragModifierComponent`**: Pulls a window out of a strip pile to join the active on-stage set.
- **`StageManagerStripVisualEffectsModifier`**: Modulates shadow radii, drop offsets, and backing blur during stage transitions.
- **`StageManagerToggleTransitionModifier`**: Animates the global transition when toggling Stage Manager mode.
- **`StageManagerWindowCycleModifier`**: Executes fluid focus cycling (`Cmd+\``) between windows on the active stage.
- **`StageManagerScreenLockTransitionModifier`**: Coordinates stage fade-out and zoom transitions during screen lock.
- **`StageManagerShowDesktopTransitionModifier`**: 4-finger spread gesture dismissing stage windows off-screen.

### 4.3 `SeedDeferralManager`
Display topology changes (e.g. connecting an external Pro Display XDR or hot-unplugging a monitor) trigger rapid bursts of resolution, scale factor, and color space notifications from WindowServer.
- To prevent layout oscillation and frame drops, `SeedDeferralManager` assigns a 64-bit monotonic epoch counter (`displayChangeSeed`).
- Window reconfiguration transactions from clients are coalesced until all connected displays have acknowledged the new seed epoch.

---

## 5. BoardServices Architecture & Mach Endpoints

Apple utilizes the **BoardServices** IPC framework (built on top of XPC and Mach messages) for high-performance, entitlement-validated communication with `WindowManager.app`.

### 5.1 Endpoint Definitions

| Service Name | Transport | Protocol / Interface | Access Constraint |
|---|---|---|---|
| `com.apple.windowmanager.server` | Mach / BoardServices | `AgentXPCProxyServerInterface` | Requires `com.apple.private.windowmanager` |
| `com.apple.windowmanager.external` | Mach / XPC | `WMExternalTilingInterface` | Requires `com.apple.private.windowmanager` |
| `com.apple.windowmanager.dragserver` | Mach / XPC | `WMDragCoordinationInterface` | Requires `com.apple.private.dock.spaces` |

### 5.2 BoardServices Domain & App-Service Identifiers
- **Domain**: `com.apple.windowmanager`
- **App Service Identifier**: `com.apple.windowmanager.app-service`
- **Mach Service Launch Notification**: `user.uid.<uid>.com.apple.windowmanager.server.launch`

Clients establish connection via `BSXPCServiceConnection` or `NSXPCConnection`:
```objc
NSXPCInterface *serverInterface = [NSXPCInterface interfaceWithProtocol:@protocol(AgentXPCProxyServerInterface)];
NSXPCInterface *clientInterface = [NSXPCInterface interfaceWithProtocol:@protocol(AgentXPCProxyClientInterface)];

NSXPCConnection *connection = [[NSXPCConnection alloc] initWithMachServiceName:@"com.apple.windowmanager.server" 
                                                                       options:0];
connection.remoteObjectInterface = serverInterface;
connection.exportedInterface = clientInterface;
connection.exportedObject = self;
[connection resume];
```

### 5.3 `AdminXPCListener` Connection Handling
Inside `WindowManager.app`, the `AdminXPCListener` validates incoming connections:
1. Inspects the client's `audit_token_t` via `xpc_connection_get_audit_token()`.
2. Validates that the client possesses the boolean entitlement `com.apple.private.windowmanager`.
3. If valid, binds the connection to a dedicated `AdminXPCConnection` session object, exposing all 53 methods of `AgentXPCProxyServerInterface`.

---

## 6. Fault Tolerance, Watchdog & Crash Recovery

Because `WindowManager.app` operates out-of-process, macOS windowing must survive daemon crashes or restarts without terminating client applications or crashing `WindowServer`.

### 6.1 State Reconstruction via WindowServer
When `WindowManager.app` restarts after a crash:
1. It connects to WindowServer via `CGSNewConnection()` and activates `SLSSpaceWindowManager`.
2. WindowServer does **not** close existing client windows. It retains the global window hierarchy and backing surfaces.
3. `WindowManager.app` queries `SLSSpaceCopySpaces()` and `SLSCopyWindowsWithOptionsAndTags()` to rebuild its `WorkspaceModelController` state.
4. It calls `xpcCommitPendingUpdatesWithCompletion:` to push the newly reconciled layout state to `Dock.app`.

### 6.2 Dead-Name Notification Handling
If a client application crashes while in a Stage Manager set or split-tiled view:
1. `WindowManager.app` receives a Mach dead-name notification (`MACH_NOTIFY_DEAD_NAME`) on the client's port.
2. It immediately unbinds the window ID from the active stage set.
3. It issues a `WMWindowTransactionAction` with ID 3 (`DestroyWindow`) to clean up staging state and triggers a re-layout of remaining windows in the active stage.

---

## 7. OmniBlack External Compositor Integration Strategy

For OmniBlack to replace or enhance macOS window management while maintaining strict compliance with the **External Compositor Boundary**:

1. **Avoid Code Injection**: OmniBlack does not inject dylibs or swizzle methods inside `WindowManager.app`, `Dock.app`, or client applications.
2. **Authoritative Registration**:
   - OmniBlack can run as the authoritative WindowManager by registering with WindowServer using `SLSSpaceWindowManager` with flag bit 26 (`0x04000000`).
   - Alternatively, OmniBlack can act as an external client via `com.apple.windowmanager.external` or direct `SLSTransaction` batching with flag bit 25 (`universal-owner`).
3. **Atomic State Transactions**:
   All repositioning and tiling actions are committed as atomic `SLSTransaction` batches, ensuring zero visual tearing and complete immunity from client-side run loop stalls.
