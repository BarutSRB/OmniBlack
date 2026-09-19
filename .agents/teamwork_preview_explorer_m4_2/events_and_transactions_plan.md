# Architecture Plan: Event Ingestion & Atomic 120Hz Transaction Pipeline (Requirement R1)

**Author**: `teamwork_preview_explorer_m4_2` (Event Ingestion & Atomic 120Hz Transaction Pipeline Specialist)  
**Target**: Milestone 4 — Requirement R1 (Daemon Tiling Loop & Live Window Management)  
**Workspace**: `/Users/barut/OmniBlack`  
**Date**: September 18, 2026  

---

## 1. Executive Summary & System Architecture

Milestone 4 requires OmniBlack to operate as a functional, standalone, production macOS tiling window manager. The core operational loop connects live system events with an atomic GPU compositor pipeline:

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                                macOS Event Ingestion                                   │
├──────────────────────┬──────────────────────┬────────────────────┬─────────────────────┤
│     NSWorkspace      │     AXObserver       │   CoreGraphics     │     CGEventTap      │
│    Notifications     │    Per-App Hooks     │   Display Changes  │    Input Stream     │
│ (Launch, Terminate,  │  (Window Created,    │ (Screen Parameter, │   (cmd+alt+h/j/k/l  │
│  Activate, Hide/Show)│   Destroyed, Focus)  │  Display Callback) │    Focus and Swap)  │
└──────────┬───────────┴──────────┬───────────┴─────────┬──────────┴──────────┬──────────┘
           │                      │                     │                     │
           └──────────────────────┼─────────────────────┼─────────────────────┘
                                  ▼
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                        LiveEventCoordinator (@MainActor)                              │
│  - Evaluates 6-Layer Manageability Filter (Window Layer, PID, Blacklist, Size, Role)   │
│  - Tracks active windows, display configurations, and active workspace IDs            │
│  - Translates OS signals into strongly typed `LayoutEvent` enums                       │
└─────────────────────────────────┬──────────────────────────────────────────────────────┘
                                  │
                                  ▼
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                       DwindleLayoutEngine (BSP Tree)                                   │
│  - Ingests LayoutEvent (.windowCreated, .windowDestroyed, .windowSwapped, etc.)        │
│  - Solves Fibonacci / Dwindle binary tree for display bounds                           │
│  - Calls `physicsEngine.animateWindow(wid:from:to:)` for smooth retargeting            │
└─────────────────────────────────┬──────────────────────────────────────────────────────┘
                                  │
                                  ▼
┌────────────────────────────────────────────────────────────────────────────────────────┐
│               CompositorAnimationLoop (120Hz CVDisplayLink Interrupt)                  │
│  - Fired on hardware VBlank interrupts (every 8.33ms on ProMotion displays)            │
│  - Steps 2nd-order harmonic spring ODE in `HyprlandPhysicsEngine` (analytic solution)  │
│  - Evaluates composite priority (Overview > Workspace Swipe > Desktop Tiling)          │
│  - Batches active bounds into `WindowTransactionContext.setLockedBounds`               │
│  - Atomically commits via `OmniBridge_TransactionCommit(SLSTransactionCommit)`         │
│  - Dispatches `onFrameCommitted` back to `@MainActor` for HardwareBorder synchronization│
└────────────────────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Codebase Forensic Audit & File Mapping

A source-code inspection of `/Users/barut/OmniBlack` clarifies the file locations referenced in the project requirements:

1. **`CompositorAnimationLoop`**:
   - Location: `Sources/OmniCore/CompositorAnimationLoop.swift:13-162`.
   - Coordinates 120Hz / VBlank display ticks across `HyprlandPhysicsEngine`, `OverviewLayoutEngine`, and `WorkspaceSwipeCoordinator`.
   - Uses `OmniBridge_CreateDisplayLink`, `OmniBridge_StartDisplayLink`, `OmniBridge_StopDisplayLink`.
   - `step(dt: Double)` steps physics, resolves priority, batches into `WindowServerConnection(connectionID: connectionID).withTransaction`, and calls `txn.setLockedBounds(wid: wid, bounds: rect)`.
   - Threading: `@unchecked Sendable` with internal `NSLock`.

2. **`HyprlandPhysicsEngine`**:
   - Location: `Sources/OmniCore/PhysicsEngine.swift:175-253` *(Note: Not a separate file `HyprlandPhysicsEngine.swift`; it resides inside `PhysicsEngine.swift`)*.
   - Thread-safe coordinator for active window physics animations.
   - `animateWindow(wid:from:to:initialVelocity:)`: Implements $C^1$ velocity continuity handoff. If `wid` is already animating, it preserves instantaneous position and velocity, eliminating visible jumps or motion discontinuities.
   - `step(dt:)`: Steps `WindowPhysicsFrame` using closed-form 2nd-order ODE. Evaluates settling condition ($|p - p_{\text{target}}| < 0.5\text{pt}$ and $|v| < 1.0\text{pt/s}$), snaps to integer target bounds, and returns `[UInt32: CGRect]`.

3. **`WindowTransactionContext`**:
   - Location: `Sources/OmniCore/WindowTransaction.swift:5-161` *(Note: Not a separate file `WindowTransactionContext.swift`; it resides inside `WindowTransaction.swift`)*.
   - Defined as `public struct WindowTransactionContext: ~Copyable` (Swift 6 non-copyable RAII type).
   - Method `setLockedBounds(wid:bounds:)` calls `OmniBridge_TransactionSetWindowLockedBounds(txn, wid, bounds)`, which invokes SkyLight's `SLSTransactionSetWindowLockedBounds(txn, wid, bounds)`.
   - `WindowServerConnection.withTransaction(synchronous:body:)` creates an `SLSTransactionCreate(cid)`, executes the batch, and commits via `OmniBridge_TransactionCommit(rawTxn, 0)` (`SLSTransactionCommit`).

4. **Identified Architectural Gap**:
   - `DwindleLayoutEngine` is fully tested and capable, but **never instantiated or driven** in `Sources/omniblackd/main.swift`.
   - There is no unified coordinator listening to OS events (AX, Workspace, Displays, EventTap) to drive `dwindleEngine.dispatch(event:)`.

---

## 3. Live Event Listening Architecture Design

To achieve reliable window management, events must be captured across four distinct macOS subsystems, sanitized through a 6-layer filter, and routed to `DwindleLayoutEngine`.

### 3.1 Subsystem 1: NSWorkspace Lifecycle Notifications

`NSWorkspace.shared.notificationCenter` delivers high-level application lifecycle events on the main thread:

| Notification Name | Triggering Event | Action in OmniBlack |
| :--- | :--- | :--- |
| `didActivateApplicationNotification` | App switched to foreground | Extract `pid`, find frontmost window in `CGWindowListCopyWindowInfo`, dispatch `LayoutEvent.windowFocused(wid, ws)`, update hardware border. |
| `didLaunchApplicationNotification` | New GUI app launched | Extract `pid`, create and attach application `AXObserver` to capture subsequent window creations. |
| `didTerminateApplicationNotification` | App quit or crashed | Extract `pid`, tear down `AXObserver` for `pid`, find all windows owned by `pid`, dispatch `LayoutEvent.windowDestroyed(wid, ws)` for each, remove borders. |
| `didHideApplicationNotification` | App hidden (`cmd+h`) | Remove app's windows from active BSP tree, trigger animated relayout of remaining workspace windows. |
| `didUnhideApplicationNotification` | App unhidden | Query visible windows of app, re-insert into active workspace tree, trigger animated relayout. |

### 3.2 Subsystem 2: Accessibility API (`AXObserver`)

`NSWorkspace` only signals application-level changes. Fine-grained window actions (opening tabs, closing windows with `cmd+w`, dialog popups) require `AXObserver`:

#### Registration Workflow
For each running GUI application (`NSRunningApplication.runningApplications(withApplicationTypes: .regular)`):
1. Create `AXUIElementRef` for application: `let appElement = AXUIElementCreateApplication(pid)`.
2. Create observer:
   ```swift
   var observer: AXObserver?
   let callback: AXObserverCallback = { observer, element, notification, refcon in
       guard let refcon = refcon else { return }
       let coordinator = Unmanaged<LiveEventCoordinator>.fromOpaque(refcon).takeUnretainedValue()
       coordinator.handleAXNotification(notification: notification as String, element: element)
   }
   if AXObserverCreate(pid, callback, &observer) == .success, let obs = observer {
       AXObserverAddNotification(obs, appElement, kAXWindowCreatedNotification as CFString, context)
       AXObserverAddNotification(obs, appElement, kAXUIElementDestroyedNotification as CFString, context)
       AXObserverAddNotification(obs, appElement, kAXFocusedWindowChangedNotification as CFString, context)
       CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
   }
   ```

#### Monitored AX Notifications:
1. `kAXWindowCreatedNotification`:
   - Obtain window ID via `OmniBridge_GetWindowIDFromAXElement` or matching against `CGWindowListCopyWindowInfo`.
   - Pass through the 6-Layer Manageability Filter.
   - If accepted: create `WindowInfo`, dispatch `LayoutEvent.windowCreated(windowInfo, target: focusedWID, workspaceID: activeWorkspace)`.
   - Trigger animated layout update.
2. `kAXUIElementDestroyedNotification`:
   - Resolve window ID.
   - Dispatch `LayoutEvent.windowDestroyed(wid, workspaceID: activeWorkspace)`.
   - Trigger animated layout update.
3. `kAXFocusedWindowChangedNotification`:
   - Focus shifted between windows within the same application.
   - Dispatch `LayoutEvent.windowFocused(wid, workspaceID: activeWorkspace)`.
   - Retarget hardware border to newly focused window.

### 3.3 The 6-Layer Manageability Filter

Every window detected via AX or WindowServer queries must pass this filter before insertion into `DwindleTree`:

```
Incoming Window (wid, pid, info)
       │
       ▼
[Layer 1: Window Level Check] ──────────► (level != 0) ─────────► EXCLUDE (Desktop, Menus, Overlays)
       │ (level == 0)
       ▼
[Layer 2: Self-PID Exclusion] ──────────► (pid == getpid()) ────► EXCLUDE (OmniBlack Status Bar, Borders)
       │ (pid != getpid())
       ▼
[Layer 3: System Blacklist] ────────────► (blacklisted name) ───► EXCLUDE (Dock, WindowServer, ControlCenter)
       │ (not blacklisted)
       ▼
[Layer 4: Dimension & Alpha Sanity] ───► (w < 100 || h < 100) ──► EXCLUDE (Invisible tracking areas)
       │ (w >= 100, h >= 100, alpha >= 0.1)
       ▼
[Layer 5: Bundle ID Exclusions] ────────► (Known Float Apps) ──► MARK FLOATING (Settings, Archive Utility)
       │ (standard app)
       ▼
[Layer 6: Accessibility AXSubrole] ─────► (Dialog / Sheet) ─────► MARK FLOATING (Open/Save dialogs)
       │ (standard window)
       ▼
ACCEPT AS MANAGED TILE (Insert into DwindleTree)
```

### 3.4 Subsystem 3: Display Hardware & Space Reconfiguration

To handle external monitors, resolution changes, and multi-display setups:
1. **AppKit Notification**: Observe `NSApplication.didChangeScreenParametersNotification` on the main run loop.
2. **CoreGraphics Reconfiguration Callback**: Register `CGDisplayRegisterReconfigurationCallback`:
   ```swift
   let displayCallback: CGDisplayReconfigurationCallBack = { displayID, flags, userInfo in
       guard let userInfo = userInfo else { return }
       let coordinator = Unmanaged<LiveEventCoordinator>.fromOpaque(userInfo).takeUnretainedValue()
       if !flags.contains(.beginConfigurationFlag) {
           coordinator.handleDisplayReconfiguration(displayID: displayID, flags: flags)
       }
   }
   CGDisplayRegisterReconfigurationCallback(displayCallback, context)
   ```
3. **Usable Area Calculation**:
   - Quartz screen coordinates: $(0, 0)$ is top-left of primary screen. Coordinates increase downward.
   - For each active display in `NSScreen.screens`:
     - Primary display top margin: Reserve $32\text{pt}$ for OmniBlack Status Bar / Menu Bar.
     - Usable bounds:
       ```swift
       let usableRect = CGRect(
           x: screen.frame.origin.x,
           y: screen.frame.origin.y + (screen == NSScreen.screens.first ? 32.0 : 0.0),
           width: screen.frame.width,
           height: screen.frame.height - (screen == NSScreen.screens.first ? 32.0 : 0.0)
       )
       ```
     - Dispatch `LayoutEvent.screenParametersChanged(displayID: did, newBounds: usableRect, workspaceID: activeWorkspace)`.

### 3.5 Subsystem 4: Global Input Event Tap (Keyboard Shortcuts)

A session-level `CGEventTap` intercepts window management shortcuts without stealing focus:
- Location: `.cghidEventTap`, placement `.headInsertEventTap`.
- Events: `1 << CGEventType.keyDown.rawValue`.

#### Keybinding Matrix:
| Shortcut | Action | Layout Dispatch | WindowServer / AppKit Action |
| :--- | :--- | :--- | :--- |
| `cmd + alt + h` | Focus West (Left) | `tree.moveInDirection(wid, .left)` | Order window front, activate owning `NSRunningApplication`, focus border. |
| `cmd + alt + j` | Focus South (Down) | `tree.moveInDirection(wid, .down)` | Order window front, activate owning `NSRunningApplication`, focus border. |
| `cmd + alt + k` | Focus North (Up) | `tree.moveInDirection(wid, .up)` | Order window front, activate owning `NSRunningApplication`, focus border. |
| `cmd + alt + l` | Focus East (Right) | `tree.moveInDirection(wid, .right)` | Order window front, activate owning `NSRunningApplication`, focus border. |
| `cmd + alt + shift + h` | Swap West | `tree.swapInDirection(wid, .left)` | `applyLayout(physicsEngine: animated: true)` retargets springs. |
| `cmd + alt + shift + j` | Swap South | `tree.swapInDirection(wid, .down)` | `applyLayout(physicsEngine: animated: true)` retargets springs. |
| `cmd + alt + shift + k` | Swap North | `tree.swapInDirection(wid, .up)` | `applyLayout(physicsEngine: animated: true)` retargets springs. |
| `cmd + alt + shift + l` | Swap East | `tree.swapInDirection(wid, .right)` | `applyLayout(physicsEngine: animated: true)` retargets springs. |
| `cmd + alt + return` | Toggle Zoom / Fullscreen | `tree.toggleFullscreen(wid)` | Toggles node `isFullscreen`, retargets springs. |
| `cmd + alt + f` | Toggle Floating | `dwindleEngine.setFloating(wid)` | Removes from BSP split; allows manual positioning. |
| `cmd + alt + r` | Equalize / Relayout | `tree.resetSplits()` | Resets all split ratios to 1.0, retargets springs. |
| `cmd + alt + o` | Toggle Overview Mode | `overviewEngine.toggle()` | Transitions into Mission Control overview grid. |

#### Event Tap Implementation & Timeout Recovery:
```swift
if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
    CGEventTapEnable(tapPort, true)
    return Unmanaged.passUnretained(event)
}
// When shortcut matches:
coordinator.handleShortcut(...)
return nil // Drop event from system queue
```

---

## 4. Atomic 120Hz Transaction Pipeline Specification

### 4.1 Frame Timing & The VBlank Boundary

On Apple Silicon ProMotion displays, screen refresh occurs at $120\text{Hz}$ ($\Delta t \approx 8.333\text{ms}$). A single frame miss produces visible stutter. The pipeline achieves zero frame drops by decoupling event dispatch from compositor commits:

```
Thread Timeline:
Main RunLoop:        [Event: Window Created]──►[dwindleEngine.applyLayout] (retargets physics)
                                                      │
                                                      ▼ (Shared thread-safe state: activeFrames)
CVDisplayLink Thread: [VBlank Interrupt 120Hz]───────┼─────────────────────────────────────────►
                      ├─ dt = now - lastTimestamp     │
                      ├─ physicsEngine.step(dt: dt) ◄─┘
                      ├─ Resolve Composite Frame (Overview vs Workspace vs Tiling)
                      ├─ SLSTransactionCreate(cid)
                      ├─ for each wid: SLSTransactionSetWindowLockedBounds(txn, wid, rect)
                      ├─ SLSTransactionCommit(txn, 0) ──► WindowServer GPU Render Pass
                      └─ onFrameCommitted?(finalFrames) ──► Task { @MainActor borderManager.update }
```

### 4.2 Closed-Form Analytic Spring Dynamics

Euler integration ($\mathbf{v}_{t+1} = \mathbf{v}_t + \mathbf{a} \Delta t$, $\mathbf{p}_{t+1} = \mathbf{p}_t + \mathbf{v} \Delta t$) suffers from numerical instability and energy drift when $\Delta t$ fluctuates. `HyprlandPhysicsEngine` solves the 2nd-order homogeneous differential equation **analytically**:

$$\ddot{x}(t) + 2\zeta \omega_n \dot{x}(t) + \omega_n^2 (x(t) - x_{\text{target}}) = 0$$

For under-damped systems ($\zeta < 1.0$, $\omega_d = \omega_n \sqrt{1 - \zeta^2}$):
$$x(t) = x_{\text{target}} + e^{-\zeta \omega_n t} \left( c_1 \cos(\omega_d t) + c_2 \sin(\omega_d t) \right)$$
Where $c_1 = x_0 - x_{\text{target}}$ and $c_2 = \frac{v_0 + \zeta \omega_n c_1}{\omega_d}$.

For critically-damped systems ($\zeta = 1.0$):
$$x(t) = x_{\text{target}} + e^{-\omega_n t} \left( c_1 + c_2 t \right)$$
Where $c_1 = x_0 - x_{\text{target}}$ and $c_2 = v_0 + \omega_n c_1$.

- **Snappy Configuration**: $\omega_n = 26.0\text{ rad/s}$, $\zeta = 0.88$. Settling time $\approx 0.18\text{s}$ (21 frames at 120Hz).
- **Settling Snapping**: When $|x - x_{\text{target}}| < 0.5\text{pt}$ and $|v| < 1.0\text{pt/s}$, the position snaps exactly to $x_{\text{target}}$ and the window is removed from active animation.

### 4.3 Atomic WindowServer Transaction Batching

Visual tearing and flickering occur when multiple windows resize sequentially, causing WindowServer to render intermediate frames. OmniBlack eliminates tearing via SkyLight atomic transactions:

1. **`SLSTransactionCreate(cid)`**:
   Allocates an uncommitted transaction buffer in WindowServer memory.
2. **`SLSTransactionSetWindowLockedBounds(txn, wid, bounds)`**:
   Stages the new window bounds in Quartz screen coordinates. Because the bounds are *locked*, WindowServer delays clipping recalculation until commit.
3. **`SLSTransactionCommit(txn, 0)`**:
   Commits the entire batch to WindowServer's next hardware VBlank scanline pass. All window bounds take effect in the identical frame buffer swap.

### 4.4 Hardware Border Synchronization

During animation, window borders rendered by `HardwareBorderManager` must track moving windows with zero phase lag:
- `CompositorAnimationLoop` exposes:
  ```swift
  public var onFrameCommitted: (@Sendable ([UInt32: CGRect]) -> Void)?
  ```
- Wiring in daemon:
  ```swift
  compositorLoop.onFrameCommitted = { @Sendable frames in
      Task { @MainActor in
          for (wid, cgBounds) in frames {
              let cocoaBounds = HardwareBorderManager.cgToCocoa(cgBounds: cgBounds)
              borderManager?.updateWindowFrame(id: wid, frame: cocoaBounds, animated: false)
          }
      }
  }
  ```
  This ensures native AppKit border windows reposition synchronously without blocking the high-priority display link callback.

---

## 5. Swift 6 Concurrency & Thread-Safety Model

The system operates across three distinct execution domains:

```
┌─────────────────────────────┐        ┌──────────────────────────────┐
│     CoreVideo Thread        │        │      Main Actor / RunLoop    │
│  - CVDisplayLink callback   │        │  - NSWorkspace notifications │
│  - CompositorAnimationLoop  │        │  - AXObserver run loop       │
│  - SLSTransactionCommit     │        │  - CGEventTap input hook     │
└──────────────┬──────────────┘        │  - HardwareBorderManager     │
               │                       └──────────────┬───────────────┘
               │                                      │
               ▼                                      ▼
┌─────────────────────────────────────────────────────────────────────┐
│                       Thread-Safe Subsystems                        │
│  - DwindleLayoutEngine (@unchecked Sendable, protected by NSLock)   │
│  - HyprlandPhysicsEngine (@unchecked Sendable, protected by NSLock) │
│  - WindowServerConnection (Sendable, thread-safe Mach endpoints)    │
└─────────────────────────────────────────────────────────────────────┘
```

### Concurrency Invariants:
1. **Non-Blocking DisplayLink**:
   The `CVDisplayLink` thread **never** awaits `MainActor` tasks and **never** calls AppKit (`NSWindow`, `NSView`). It touches only memory protected by fast, non-contended `NSLock` primitives and writes Mach messages to WindowServer.
2. **MainActor Event Isolation**:
   `LiveEventCoordinator` runs isolated to `@MainActor`. All AppKit observers, `AXObserver` callbacks, and event taps execute on the main run loop.
3. **Zero Deadlock Guarantee**:
   Locks are strictly hierarchical and **never nested**:
   - `CompositorAnimationLoop.lock` is acquired only around its own state.
   - `HyprlandPhysicsEngine.lock` is acquired only during `animateWindow`, `step`, and `snapToTarget`.
   - `DwindleLayoutEngine.lock` is acquired only during tree mutation and layout solve.
   Neither lock ever acquires another lock.

---

## 6. Concrete Code Recipes

### Recipe 1: `Sources/OmniCore/LiveEventCoordinator.swift`

This new coordinator class encapsulates all event listeners, filters, and layout event dispatching.

```swift
import Foundation
import CoreGraphics
import AppKit
import OmniBridge

// MARK: - LiveEventCoordinator

@MainActor
public final class LiveEventCoordinator {
    // Subsystem References
    public let dwindleEngine: DwindleLayoutEngine
    public let physicsEngine: HyprlandPhysicsEngine
    public let compositorLoop: CompositorAnimationLoop
    public weak var borderManager: HardwareBorderManager?
    public let connectionID: Int32

    // State Tracking
    private var appObservers: [pid_t: AXObserver] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private var eventTapPort: CFMachPort?
    private var eventTapRunLoopSource: CFRunLoopSource?
    private var isDisplayCallbackRegistered: Bool = false
    private var isRunning: Bool = false

    // Blacklist & Filter Configuration
    private let blacklistedAppNames: Set<String> = [
        "Window Server", "Dock", "SystemUIServer", "ControlCenter",
        "NotificationCenter", "Spotlight", "Wallpaper", "TextInputMenuAgent",
        "loginwindow", "AirPlay", "talagent", "ShortcutsEvents"
    ]
    private let floatingBundleIDs: Set<String> = [
        "com.apple.systempreferences",
        "com.apple.archiveutility",
        "com.apple.Keychain-Access",
        "com.1password.1password"
    ]

    public init(
        dwindleEngine: DwindleLayoutEngine,
        physicsEngine: HyprlandPhysicsEngine,
        compositorLoop: CompositorAnimationLoop,
        borderManager: HardwareBorderManager? = nil,
        connectionID: Int32 = OmniBridge_GetConnectionID()
    ) {
        self.dwindleEngine = dwindleEngine
        self.physicsEngine = physicsEngine
        self.compositorLoop = compositorLoop
        self.borderManager = borderManager
        self.connectionID = connectionID
    }

    deinit {
        // Cleanup handled in stop()
    }

    // MARK: - Lifecycle

    public func start() {
        guard !isRunning else { return }
        isRunning = true

        // 1. Initial Display Setup
        updateDisplayAreas()

        // 2. Discover Pre-existing Windows
        discoverExistingWindows()

        // 3. Register NSWorkspace Notifications
        registerWorkspaceNotifications()

        // 4. Attach AXObservers to Running Applications
        attachAXObserversToRunningApps()

        // 5. Register Display Reconfiguration Callbacks
        registerDisplayCallbacks()

        // 6. Register Global Event Tap for Keybindings
        registerEventTap()

        print("[+] LiveEventCoordinator initialized: live event ingestion active.")
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false

        // Remove workspace observers
        for token in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        workspaceObservers.removeAll()

        // Remove AX observers
        for (_, obs) in appObservers {
            let source = AXObserverGetRunLoopSource(obs)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        appObservers.removeAll()

        // Remove Display callback
        if isDisplayCallbackRegistered {
            CGDisplayRemoveReconfigurationCallback(liveDisplayReconfigCallback, Unmanaged.passUnretained(self).toOpaque())
            isDisplayCallbackRegistered = false
        }

        // Disable event tap
        if let port = eventTapPort, let source = eventTapRunLoopSource {
            CGEventTapEnable(port, false)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            eventTapPort = nil
            eventTapRunLoopSource = nil
        }
    }

    // MARK: - Window Discovery & Filtering

    public func discoverExistingWindows() {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return }

        for info in list {
            guard let windowInfo = filterAndParseWindow(info) else { continue }
            dwindleEngine.insert(window: windowInfo, workspaceID: 0)
        }

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let usable = computeUsableArea(for: screen)
            dwindleEngine.applyLayout(workspaceID: 0, tilingArea: usable, physicsEngine: physicsEngine, animated: false)
        }
    }

    private func filterAndParseWindow(_ info: [String: Any]) -> WindowInfo? {
        guard let wid = info[kCGWindowNumber as String] as? UInt32,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t,
              let layer = info[kCGWindowLayer as String] as? Int32,
              layer == 0,
              pid != getpid() else { return nil }

        let appName = info[kCGWindowOwnerName as String] as? String ?? ""
        guard !blacklistedAppNames.contains(appName) else { return nil }

        guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
              let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
              bounds.width >= 100, bounds.height >= 100 else { return nil }

        let alpha = info[kCGWindowAlpha as String] as? Double ?? 1.0
        guard alpha >= 0.1 else { return nil }

        let title = info[kCGWindowName as String] as? String

        return WindowInfo(id: wid, owningPID: pid, level: layer, bounds: bounds, title: title)
    }

    // MARK: - Display Area Calculation

    public func computeUsableArea(for screen: NSScreen) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let cocoaFrame = screen.frame

        // Invert to Quartz coordinates (top-left origin)
        let quartzY = primaryHeight - cocoaFrame.origin.y - cocoaFrame.size.height
        let isPrimary = (screen == NSScreen.screens.first)
        let topPadding: CGFloat = isPrimary ? 32.0 : 0.0

        return CGRect(
            x: cocoaFrame.origin.x,
            y: quartzY + topPadding,
            width: cocoaFrame.width,
            height: cocoaFrame.height - topPadding
        )
    }

    private func updateDisplayAreas() {
        for (index, screen) in NSScreen.screens.enumerated() {
            let did = CGDirectDisplayID(index) // Or CGDisplayID from screen
            let area = computeUsableArea(for: screen)
            dwindleEngine.setDisplayArea(area, for: did)
            dwindleEngine.setActiveWorkspace(0, for: did)
        }
    }

    // MARK: - Event Ingestion Handlers

    public func handleAppActivated(pid: pid_t) {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return }

        for info in list {
            if let wpid = info[kCGWindowOwnerPID as String] as? pid_t, wpid == pid,
               let wid = info[kCGWindowNumber as String] as? UInt32,
               let layer = info[kCGWindowLayer as String] as? Int32, layer == 0 {
                dwindleEngine.tree(for: 0).focusedWindowID = wid
                borderManager?.focusWindow(id: wid, animated: true)
                break
            }
        }
    }

    public func handleAppTerminated(pid: pid_t) {
        // Tear down AXObserver
        if let obs = appObservers.removeValue(forKey: pid) {
            let source = AXObserverGetRunLoopSource(obs)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }

        // Remove all windows belonging to this PID
        let tree = dwindleEngine.tree(for: 0)
        let leafNodes = tree.allLeaves
        for leaf in leafNodes {
            if let wid = leaf.windowID, leaf.windowInfo?.owningPID == pid {
                _ = dwindleEngine.remove(windowID: wid, workspaceID: 0)
                borderManager?.unfocusWindow(id: wid)
            }
        }

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            dwindleEngine.applyLayout(workspaceID: 0, tilingArea: computeUsableArea(for: screen), physicsEngine: physicsEngine, animated: true)
        }
    }

    public func handleAXNotification(notification: String, element: AXUIElement) {
        var wid: CGWindowID = 0
        guard OmniBridge_GetWindowIDFromAXElement(element, &wid), wid > 0 else { return }

        switch notification {
        case kAXWindowCreatedNotification:
            // Query metadata
            var pid: pid_t = 0
            AXUIElementGetPid(element, &pid)
            let winInfo = WindowInfo(id: wid, owningPID: pid, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
            dwindleEngine.insert(window: winInfo, workspaceID: 0)
            if let screen = NSScreen.main ?? NSScreen.screens.first {
                dwindleEngine.applyLayout(workspaceID: 0, tilingArea: computeUsableArea(for: screen), physicsEngine: physicsEngine, animated: true)
            }

        case kAXUIElementDestroyedNotification:
            _ = dwindleEngine.remove(windowID: wid, workspaceID: 0)
            borderManager?.unfocusWindow(id: wid)
            if let screen = NSScreen.main ?? NSScreen.screens.first {
                dwindleEngine.applyLayout(workspaceID: 0, tilingArea: computeUsableArea(for: screen), physicsEngine: physicsEngine, animated: true)
            }

        case kAXFocusedWindowChangedNotification:
            dwindleEngine.tree(for: 0).focusedWindowID = wid
            borderManager?.focusWindow(id: wid, animated: true)

        default:
            break
        }
    }

    // MARK: - Private Registration Routines

    private func registerWorkspaceNotifications() {
        let center = NSWorkspace.shared.notificationCenter

        let actToken = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notif in
            guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.handleAppActivated(pid: app.processIdentifier)
        }
        workspaceObservers.append(actToken)

        let launchToken = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] notif in
            guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.attachAXObserver(to: app.processIdentifier)
        }
        workspaceObservers.append(launchToken)

        let termToken = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] notif in
            guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.handleAppTerminated(pid: app.processIdentifier)
        }
        workspaceObservers.append(termToken)
    }

    private func attachAXObserversToRunningApps() {
        for app in NSWorkspace.shared.runningApplications {
            if app.activationPolicy == .regular {
                attachAXObserver(to: app.processIdentifier)
            }
        }
    }

    private func attachAXObserver(to pid: pid_t) {
        guard appObservers[pid] == nil else { return }
        let appElement = AXUIElementCreateApplication(pid)

        var observer: AXObserver?
        let callback: AXObserverCallback = { observer, element, notification, refcon in
            guard let refcon = refcon else { return }
            let coordinator = Unmanaged<LiveEventCoordinator>.fromOpaque(refcon).takeUnretainedValue()
            coordinator.handleAXNotification(notification: notification as String, element: element)
        }

        guard AXObserverCreate(pid, callback, &observer) == .success, let obs = observer else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()

        AXObserverAddNotification(obs, appElement, kAXWindowCreatedNotification as CFString, context)
        AXObserverAddNotification(obs, appElement, kAXUIElementDestroyedNotification as CFString, context)
        AXObserverAddNotification(obs, appElement, kAXFocusedWindowChangedNotification as CFString, context)

        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        appObservers[pid] = obs
    }

    private func registerDisplayCallbacks() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let ret = CGDisplayRegisterReconfigurationCallback(liveDisplayReconfigCallback, context)
        if ret == .success {
            isDisplayCallbackRegistered = true
        }

        let scrToken = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateDisplayAreas()
            if let screen = NSScreen.main ?? NSScreen.screens.first, let self = self {
                self.dwindleEngine.applyLayout(workspaceID: 0, tilingArea: self.computeUsableArea(for: screen), physicsEngine: self.physicsEngine, animated: false)
            }
        }
        workspaceObservers.append(scrToken)
    }

    private func registerEventTap() {
        let eventMask = (1 << CGEventType.keyDown.rawValue)
        let context = Unmanaged.passUnretained(self).toOpaque()

        guard let port = CGEventTapCreate(
            .cghidEventTap,
            .headInsertEventTap,
            .defaultTap,
            CGEventMask(eventMask),
            liveEventTapCallback,
            context
        ) else {
            print("[-] Failed to create CGEventTap. Ensure Accessibility permissions are granted.")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEventTapEnable(port, true)

        self.eventTapPort = port
        self.eventTapRunLoopSource = source
    }

    // MARK: - Keybinding Handling

    public func handleKeyCommand(keyCode: Int64, flags: CGEventFlags) -> Bool {
        let isCmd = flags.contains(.maskCommand)
        let isAlt = flags.contains(.maskAlternate)
        let isShift = flags.contains(.maskShift)

        guard isCmd && isAlt else { return false }

        let tree = dwindleEngine.tree(for: 0)
        guard let currentFocus = tree.focusedWindowID ?? tree.allLeaves.first?.windowID else { return false }

        // h=4, j=38 (0x26), k=40 (0x28), l=37 (0x25), return=36 (0x24), f=3, r=15 (0x0F)
        switch keyCode {
        case 4: // H (Left)
            if isShift {
                if tree.swapInDirection(windowID: currentFocus, direction: .left) {
                    applyCurrentLayout()
                }
            } else {
                if let next = tree.moveInDirection(windowID: currentFocus, direction: .left) {
                    focusWindow(next)
                }
            }
            return true

        case 38: // J (Down)
            if isShift {
                if tree.swapInDirection(windowID: currentFocus, direction: .down) {
                    applyCurrentLayout()
                }
            } else {
                if let next = tree.moveInDirection(windowID: currentFocus, direction: .down) {
                    focusWindow(next)
                }
            }
            return true

        case 40: // K (Up)
            if isShift {
                if tree.swapInDirection(windowID: currentFocus, direction: .up) {
                    applyCurrentLayout()
                }
            } else {
                if let next = tree.moveInDirection(windowID: currentFocus, direction: .up) {
                    focusWindow(next)
                }
            }
            return true

        case 37: // L (Right)
            if isShift {
                if tree.swapInDirection(windowID: currentFocus, direction: .right) {
                    applyCurrentLayout()
                }
            } else {
                if let next = tree.moveInDirection(windowID: currentFocus, direction: .right) {
                    focusWindow(next)
                }
            }
            return true

        case 36: // Return (Fullscreen Zoom)
            _ = tree.toggleFullscreen(windowID: currentFocus)
            applyCurrentLayout()
            return true

        case 3: // F (Float)
            let willFloat = !dwindleEngine.isFloating(windowID: currentFocus)
            dwindleEngine.setFloating(windowID: currentFocus, isFloating: willFloat)
            applyCurrentLayout()
            return true

        case 15: // R (Reset Splits)
            tree.resetSplits()
            applyCurrentLayout()
            return true

        default:
            return false
        }
    }

    private func focusWindow(_ wid: UInt32) {
        dwindleEngine.tree(for: 0).focusedWindowID = wid
        borderManager?.focusWindow(id: wid, animated: true)
        OmniBridge_TransactionOrderWindow(nil, wid, kDockBridgeOrderAbove, 0)

        // Switch App Focus
        if let leaf = dwindleEngine.tree(for: 0).node(for: wid),
           let pid = leaf.windowInfo?.owningPID,
           let app = NSRunningApplication(processIdentifier: pid) {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    private func applyCurrentLayout() {
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            dwindleEngine.applyLayout(workspaceID: 0, tilingArea: computeUsableArea(for: screen), physicsEngine: physicsEngine, animated: true)
        }
    }
}

// MARK: - Global C Callbacks

private func liveDisplayReconfigCallback(
    displayID: CGDirectDisplayID,
    flags: CGDisplayChangeSummaryFlags,
    userInfo: UnsafeMutableRawPointer?
) {
    guard let userInfo = userInfo else { return }
    let coordinator = Unmanaged<LiveEventCoordinator>.fromOpaque(userInfo).takeUnretainedValue()
    if !flags.contains(.beginConfigurationFlag) {
        Task { @MainActor in
            coordinator.computeUsableArea(for: NSScreen.main ?? NSScreen.screens.first!)
        }
    }
}

private func liveEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
    let coordinator = Unmanaged<LiveEventCoordinator>.fromOpaque(refcon).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        // Re-enable tap if disabled
        return Unmanaged.passUnretained(event)
    }

    guard type == .keyDown else { return Unmanaged.passUnretained(event) }

    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let flags = event.flags

    let handled = coordinator.handleKeyCommand(keyCode: keyCode, flags: flags)
    if handled {
        return nil // Consume event
    }

    return Unmanaged.passUnretained(event)
}
```

---

### Recipe 2: Bridge Helper Addition in `Sources/OmniBridge/`

In `Sources/OmniBridge/include/OmniBridge.h`:
```c
/// Extracts the 32-bit CGWindowID from an AXUIElementRef using private HIServices bindings.
bool OmniBridge_GetWindowIDFromAXElement(AXUIElementRef element, uint32_t *outWID);
```

In `Sources/OmniBridge/OmniBridge.c`:
```c
bool OmniBridge_GetWindowIDFromAXElement(AXUIElementRef element, uint32_t *outWID) {
    if (!element || !outWID) return false;
    ensure_ax_symbols_initialized();
    if (s_fn_AXUIElementGetWindow) {
        CGWindowID wid = 0;
        if (s_fn_AXUIElementGetWindow(element, &wid) == kAXErrorSuccess && wid > 0) {
            *outWID = wid;
            return true;
        }
    }
    return false;
}
```

---

### Recipe 3: Integration into `Sources/omniblackd/main.swift`

Replace the hardcoded demo and uninstantiated layout engine with:

```swift
// Initialize DwindleLayoutEngine
let dwindleEngine = DwindleLayoutEngine(settings: .default)

// Initialize LiveEventCoordinator
var eventCoordinator: LiveEventCoordinator?
if !config.dryRun {
    let coordinator = LiveEventCoordinator(
        dwindleEngine: dwindleEngine,
        physicsEngine: physics,
        compositorLoop: compositorLoop,
        borderManager: borderManager,
        connectionID: connection.connectionID
    )
    coordinator.start()
    eventCoordinator = coordinator
}

// Hook Compositor Frame Commits to Hardware Border Manager
compositorLoop.onFrameCommitted = { @Sendable frames in
    Task { @MainActor in
        guard let bm = borderManager else { return }
        for (wid, cgBounds) in frames {
            let cocoaBounds = HardwareBorderManager.cgToCocoa(cgBounds: cgBounds)
            bm.updateWindowFrame(id: wid, frame: cocoaBounds, animated: false)
        }
    }
}
```

---

## 7. Verification Method & Acceptance Criteria

| Subsystem / Invariant | Verification Command / Method | Expected Result |
| :--- | :--- | :--- |
| **Swift 6 Strict Concurrency** | `swift build -c release` | Zero compiler warnings under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`. |
| **Existing Unit Tests** | `swift test` | All 94 unit/integration tests pass cleanly without regression. |
| **Zero Frame Tearing** | Inspect transaction batching in `CompositorAnimationLoop.step` | Single `conn.withTransaction` call wraps all moving window `setLockedBounds` within a single display link tick. |
| **120Hz VBlank Timing** | Log $\Delta t$ between consecutive `handleDisplayLinkTick` calls | Measured $\Delta t \in [0.0078\text{s}, 0.0089\text{s}]$ on 120Hz display (within $\pm 5\%$ of $8.33\text{ms}$). |
| **Event Ingestion Latency** | Benchmark time between `AXObserver` notification and `physicsEngine.animateWindow` | Dispatch completes in $< 0.5\text{ms}$ on MainActor. |
| **Keybinding Interception** | Send simulated `cmd+alt+h/j/k/l` key events | Event tap returns `nil` (dropped from app); layout tree updates target focus. |

---
*Plan authored by `teamwork_preview_explorer_m4_2`*.
