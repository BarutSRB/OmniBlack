# Technical Survey & Implementation Plan: Requirements R1, R4, and R5
**Author**: `teamwork_preview_explorer_survey_3` (Teamwork Explorer / Systems Architect)  
**Date**: September 18, 2026  
**Workspace**: `/Users/barut/OmniBlack`  
**Target Scope**: 
- **Requirement R1**: Daemon Tiling Loop & Live Window Management
- **Requirement R4**: Production Mission Control Overview Integration
- **Requirement R5**: Watchdog Exponential Backoff & Fault Resilience
**Authoritative Basis**: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (Update `2026-09-18T10:20:57Z`), `PLAN.md`, `MASTER_VERIFICATION_REPORT.md`, and `forensic_audit_report.md`

---

## 1. Executive Summary & Problem Formulation

The forensic audits (`MASTER_VERIFICATION_REPORT.md` and `forensic_audit_report.md`) established that while the OmniBlack repository contains high-quality mathematical engines, Swift 6 strict concurrency scaffolding, and native C/Objective-C bindings, its primary operational targets suffer from severe disconnects:
1. **Requirement R1 Deficit**: `DwindleLayoutEngine` and `DwindleTree` in `Sources/OmniCore/` are never imported, instantiated, or wired in `Sources/omniblackd/main.swift`. In normal daemon execution, zero application windows are discovered, tracked, or tiled.
2. **Requirement R4 Deficit**: Mission Control overview in `Sources/omniblackd/main.swift:298-328` executes only under the `--overview-toggle` CLI flag as an artificial demo that registers 4 hardcoded fake windows ("Terminal", "VSCode", "Chrome", "Music"), steps them for 60 frames (0.5s), and immediately terminates via `exit(0)`.
3. **Requirement R5 Deficit**: `WatchdogSupervisor.swift:334-352` executes a tight restart loop with zero backoff delay (exhausting restart budgets within milliseconds on continuous failures). Furthermore, dead-name port deallocation logic compiled in `OmniBridge.c:705-773` is never invoked from Swift.

This document delivers an exhaustive, source-code-grounded technical survey and concrete implementation architecture to eliminate these deficits and transform OmniBlack into a functional, standalone, production-ready tiling window manager.

---

## 2. Requirement R1: Daemon Tiling Loop & Live Window Management

### 2.1 Current Codebase State & Forensic Citations

In `Sources/omniblackd/main.swift`:
- Lines 4–6 import `OmniBridge`, `OmniCore`, and `OmniUI`.
- Lines 285–296 instantiate `OverviewLayoutEngine`, `WorkspaceSwipeCoordinator`, `MultiTouchGestureEngine`, `HyprlandPhysicsEngine`, and `CompositorAnimationLoop`.
- **Finding**: Searching `Sources/omniblackd/main.swift` for `DwindleLayoutEngine`, `DwindleTree`, or `LayoutEvent` yields **0 matches**.
- In `Sources/OmniCore/DwindleLayoutEngine.swift`:
  - Lines 8–25 define `LayoutEvent` (`windowCreated`, `windowDestroyed`, `windowFocused`, `windowSwapped`, `directionalMove`, `ratioAdjusted`, `screenParametersChanged`, `relayoutRequested`).
  - Lines 129–184 implement `insert`, `remove`, and `swap`.
  - Lines 233–296 implement `applyLayout` with physics spring animations and atomic `WindowTransactionContext` batches.
  - Lines 322–401 implement `dispatch(event:tilingArea:connection:physicsEngine:animated:)`.

### 2.2 Live Window Enumeration & WindowServer Discovery

To discover existing on-screen windows at startup, `omniblackd` must invoke CoreGraphics window server queries:
```swift
let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
guard let rawList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
    return []
}
```

#### Detailed Dictionary Key Extraction
| CoreGraphics Dictionary Key | Type | Description in OmniBlack |
| :--- | :--- | :--- |
| `kCGWindowNumber as String` | `UInt32` | 32-bit WindowServer window identifier (`wid` / `WindowID`). |
| `kCGWindowOwnerPID as String` | `pid_t` | POSIX Process Identifier of the owning application. |
| `kCGWindowLayer as String` | `Int32` | Window z-index layer (`0` for standard document/application windows). |
| `kCGWindowBounds as String` | `CFDictionary` | Serialized rectangle converted via `CGRect(dictionaryRepresentation:)`. |
| `kCGWindowOwnerName as String` | `String` | Executable/application name (e.g. `"iTerm2"`, `"Google Chrome"`). |
| `kCGWindowName as String` | `String?` | Title of the window (e.g. `"omniblackd — main.swift"`). |
| `kCGWindowAlpha as String` | `Double?` | Alpha opacity (`0.0` to `1.0`). |
| `kCGWindowSharingState as String`| `Int32` | Window sharing/capture eligibility flag. |
| `kCGWindowIsOnscreen as String` | `Bool?` | Boolean indicating active rendering on a visible display. |

#### Screen Coordinate Systems & Normalization
- **Quartz / SkyLight Coordinate System**: Origin `(0, 0)` is at the **top-left** of the primary display. Coordinates increase downward ($+Y$ down).
- **Cocoa / AppKit Coordinate System**: Origin `(0, 0)` is at the **bottom-left** of the primary display. Coordinates increase upward ($+Y$ up).
- **OmniCore Rule**: `DwindleLayoutEngine`, `DwindleTree`, `WindowTransactionContext.setLockedBounds`, and `SLSTransactionSetWindowLockedBounds` **strictly operate in Quartz display coordinates (top-left origin)**.
- In `HardwareBorderManager.swift:368-377`, conversion between Quartz and Cocoa coordinates is handled via:
  ```swift
  public static func cgToCocoa(cgBounds: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
      return CGRect(
          x: cgBounds.origin.x,
          y: primaryScreenHeight - cgBounds.origin.y - cgBounds.size.height,
          width: cgBounds.size.width,
          height: cgBounds.size.height
      )
  }
  ```
  For layout calculations and WindowServer transactions, **Quartz coordinates must be preserved directly** without AppKit inversion.

---

### 2.3 Strict Exclusion & Filtering Matrix (Manageable vs Non-Manageable)

A window manager must not attempt to tile desktop icons, the status bar, HUD overlays, or modal alerts. The following 6-layer filter must be evaluated before inserting any window into `DwindleTree`:

```
Incoming CGWindowInfo Dictionary
               │
               ▼
   [Layer 1: Window Level Check] ──────────► (layer != 0) ─────────► EXCLUDE (Ignore / Pass-through)
               │ (layer == 0)
               ▼
   [Layer 2: Self-PID Exclusion] ──────────► (pid == getpid()) ────► EXCLUDE (OmniBlack UI)
               │ (pid != getpid())
               ▼
   [Layer 3: System Agent Blacklist] ──────► (System/Daemon Name) ─► EXCLUDE (Dock, WindowServer, etc.)
               │
               ▼
   [Layer 4: Dimension & Alpha Sanity] ───► (w < 100 || h < 100) ─► EXCLUDE (Offscreen/Zero-size)
               │
               ▼
   [Layer 5: Bundle ID Exclusions] ────────► (Known Float Apps) ──► FLOAT (Track without Tiling)
               │
               ▼
   [Layer 6: Accessibility AXSubrole] ─────► (Dialog / Sheet) ─────► FLOAT (Exclude from BSP Split)
               │
               ▼
     ACCEPT AS MANAGED TILE
  (Insert into DwindleTree)
```

#### Detailed Filtering Rules Matrix
| Filter Layer | Test Expression | Action | Rationale & Examples |
| :--- | :--- | :---: | :--- |
| **1. Window Layer** | `layer != 0` | **Exclude** | Desktop (`layer < 0`), Floating panels (`3`), Modal sheets (`8`), Dock (`20`), Menu bar/OmniBlack Status Bar (`25`), Lock screen (`> 25`). |
| **2. Self PID** | `ownerPID == getpid()` | **Exclude** | Prevents OmniBlack from tiling its own `StatusBarWindow`, `HardwareBorderWindow`, and `DesktopShellWindow`. |
| **3. System Agents** | `blacklistedProcessNames.contains(ownerName)` | **Exclude** | Ignores system daemons: `"Window Server"`, `"Dock"`, `"SystemUIServer"`, `"ControlCenter"`, `"NotificationCenter"`, `"Spotlight"`, `"Wallpaper"`, `"TextInputMenuAgent"`, `"loginwindow"`, `"AirPlay"`, `"talagent"`, `"ShortcutsEvents"`. |
| **4. Geometry Bounds** | `bounds.width < 100 \|\| bounds.height < 100 \|\| alpha < 0.1` | **Exclude** | Filters out zero-pixel tracking areas, invisible background windows, audio players with hidden UIs. |
| **5. Application Bundle ID**| `excludedBundleIDs.contains(bundleID)` | **Mark Floating** | Known utilities that should never be tiled into halves: `com.apple.systempreferences` (System Settings), `com.apple.archiveutility`, `com.apple.Keychain-Access`, `com.1password.1password`. |
| **6. AX Subrole Inspection**| `subrole == kAXDialogSubrole \|\| subrole == kAXFloatingWindowSubrole` | **Mark Floating** | Open/Save panels, alert boxes, font choosers. Verified via `OmniBridge_CopyWindowAXElement` and `AXUIElementCopyAttributeValue(element, kAXSubroleAttribute)`. |

---

### 2.4 Live Event Ingestion Architecture

A static snapshot is insufficient; the window manager must react dynamically to application lifecycles, user input, and screen hardware changes.

```
┌────────────────────────────────────────────────────────────────────────┐
│                        macOS Event Sources                             │
├──────────────────┬──────────────────┬─────────────────┬────────────────┤
│   NSWorkspace    │   AXObserver     │  SkyLight CGS   │  CGEventTap    │
│  Notifications   │   Application    │   Notify Proc   │  Input Stream  │
│  (App Launch,    │  (Window Create, │  (Space/Display │  (Hotkeys &    │
│  Quit, Activate) │  Destroy, Focus) │   100, 902, did)│  Mouse Click)  │
└─────────┬────────┴─────────┬────────┴────────┬────────┴────────┬───────┘
          │                  │                 │                 │
          ▼                  ▼                 ▼                 ▼
┌────────────────────────────────────────────────────────────────────────┐
│                     WindowManagerCoordinator                           │
│  - Deduplicates events                                                 │
│  - Queries window metadata via CGWindowListCopyWindowInfo              │
│  - Filters out unmanageable windows                                    │
│  - Maps target display & active workspace ID                           │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│                     DwindleLayoutEngine (BSP)                          │
│  - Ingests LayoutEvent (.windowCreated, .windowDestroyed, etc.)        │
│  - Solves Fibonacci / Dwindle binary tree for display bounds           │
│  - Sets animation targets in HyprlandPhysicsEngine                     │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│              CompositorAnimationLoop (120Hz VBlank)                    │
│  - Steps physics oscillators (analytic 2nd-order ODE)                  │
│  - Batches window bounds into WindowTransactionContext                 │
│  - Dispatches atomic SLSTransactionCommit to WindowServer              │
└────────────────────────────────────────────────────────────────────────┘
```

#### Tri-Layer Event Ingestion Implementation Details:
1. **Workspace Application Level (`NSWorkspace.shared.notificationCenter`)**:
   - `NSWorkspace.didActivateApplicationNotification`: Triggers active application focus shift. Frontmost window is resolved via `CGWindowListCopyWindowInfo` and dispatched as `LayoutEvent.windowFocused(wid, workspaceID: activeSpace)`.
   - `NSWorkspace.didLaunchApplicationNotification`: Triggers immediate inspection of new windows and attaches an `AXObserver` to the newly launched application.
   - `NSWorkspace.didTerminateApplicationNotification`: Removes all windows belonging to `terminatedApp.processIdentifier` via `LayoutEvent.windowDestroyed(wid)`.
   - `NSWorkspace.didHideApplicationNotification` / `didUnhideApplicationNotification`: Toggles window presence in the tree.

2. **Accessibility Window Level (`AXObserver`)**:
   - For every running GUI application (`NSRunningApplication.runningApplications(withApplicationTypes: .regular)`), create an `AXObserver`:
     ```swift
     var observer: AXObserver?
     if AXObserverCreate(appPID, { observer, element, notification, refcon in
         let coordinator = Unmanaged<WindowManagerCoordinator>.fromOpaque(refcon!).takeUnretainedValue()
         coordinator.handleAXNotification(notification: notification as String, element: element)
     }, &observer) == .success, let obs = observer {
         AXObserverAddNotification(obs, appElement, kAXWindowCreatedNotification as CFString, context)
         AXObserverAddNotification(obs, appElement, kAXUIElementDestroyedNotification as CFString, context)
         AXObserverAddNotification(obs, appElement, kAXFocusedWindowChangedNotification as CFString, context)
         CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
     }
     ```
   - When `kAXWindowCreatedNotification` fires, extract `CGWindowID` using `_AXUIElementGetWindow(element, &wid)` or match via `CGWindowListCopyWindowInfo`.

3. **Display Hardware & Space Reconfiguration**:
   - `NSApplication.didChangeScreenParametersNotification` and `CGDisplayRegisterReconfigurationCallback`:
     When a display is plugged in, unplugged, or resolution changes:
     Query `NSScreen.screens` to calculate new tiling areas (excluding menu bar / status bar).
     Dispatch `LayoutEvent.screenParametersChanged(displayID: did, newBounds: newArea, workspaceID: activeSpace)`.

4. **Input Event Taps (`CGEventTapCreate`)**:
   - Intercept global key bindings:
     - `cmd + alt + h/j/k/l` or arrows: Directional focus traversal (`LayoutEvent.directionalMove(focusedWID, dir)`).
     - `cmd + alt + shift + h/j/k/l`: Swap windows in direction (`dwindleTree.swapInDirection`).
     - `cmd + alt + return`: Toggle fullscreen / zoom (`dwindleTree.toggleFullscreen`).
     - `cmd + alt + f`: Toggle floating state.
     - `cmd + alt + e`: Equalize splits (`relayoutRequested`).

---

### 2.5 Atomic Transaction Dispatch & Physics Compositor Pipeline

Once `DwindleLayoutEngine.solve(workspaceID:tilingArea:)` computes target frames:
1. **Physics Retargeting**:
   If `animated = true`, `dwindleEngine.applyLayout(..., physicsEngine: physicsEngine, animated: true)` calls:
   ```swift
   physicsEngine.animateWindow(wid: wid, from: lastKnownFrames[wid] ?? targetRect, to: targetRect)
   ```
   This does **not** instantly mutate WindowServer. Instead, it instantiates closed-form 2nd-order harmonic spring oscillators with initial conditions $(\mathbf{p}_0, \mathbf{v}_0)$.

2. **120Hz VBlank Synchronization (`CompositorAnimationLoop.swift:104-152`)**:
   - The hardware display link (`CVDisplayLink`) invokes `CompositorAnimationLoop.step(dt: 1.0/120.0)` on every VBlank interrupt.
   - `physicsEngine.step(dt: dt)` advances the analytic spring ODE:
     $$p(t) = p_{\text{target}} + e^{-\zeta \omega_n t} \left( c_1 \cos(\omega_d t) + c_2 \sin(\omega_d t) \right)$$
   - It gathers the current frame rectangle for all active windows into `physicsFrames: [UInt32: CGRect]`.

3. **Atomic WindowServer Batch Commit (`WindowTransactionContext`)**:
   ```swift
   let conn = WindowServerConnection(connectionID: connectionID)
   try conn.withTransaction { txn in
       for (wid, bounds) in physicsFrames {
           txn.setLockedBounds(wid: wid, bounds: bounds)
       }
   }
   ```
   Under the hood:
   - `OmniBridge_TransactionCreate(cid)` allocates an uncommitted SkyLight transaction buffer `SLSTransactionCreate(cid)`.
   - `txn.setLockedBounds(wid: wid, bounds: bounds)` calls `SLSTransactionSetWindowLockedBounds(txn, wid, bounds)`.
   - `withTransaction` completes by calling `OmniBridge_TransactionCommit(rawTxn, 0)` (`SLSTransactionCommit(txn, 0)`).
   - **Result**: All window coordinates and sizes are atomically updated in the GPU compositor in a single VBlank render pass. Tearing, visual jitter, and white frame flash during resizing are mathematically and physically eliminated.

---

## 3. Requirement R4: Production Mission Control Overview Integration

### 3.1 Forensic Analysis of Current Mock

In `Sources/omniblackd/main.swift:298-328`:
```swift
if let testMode = config.testOverview {
    print("[*] Running Mission Control overview demonstration (mode: \(testMode))...")
    // Register 4 mock windows
    overviewEngine.registerWindow(windowID: 1, closedFrame: CGRect(x: 50, y: 50, width: 800, height: 500), title: "Terminal", appName: "com.apple.Terminal")
    overviewEngine.registerWindow(windowID: 2, closedFrame: CGRect(x: 900, y: 50, width: 950, height: 500), title: "Editor", appName: "com.microsoft.VSCode")
    overviewEngine.registerWindow(windowID: 3, closedFrame: CGRect(x: 50, y: 600, width: 900, height: 420), title: "Browser", appName: "com.google.Chrome")
    overviewEngine.registerWindow(windowID: 4, closedFrame: CGRect(x: 1000, y: 600, width: 850, height: 420), title: "Music", appName: "com.apple.Music")
    ...
    exit(0)
}
```
- **Deficit**: Hardcoded mock window IDs (`1`, `2`, `3`, `4`) with simulated bounds. Runs 60 iterations and calls `exit(0)`.
- **Remediation**: Eliminate the standalone termination. Make `OverviewLayoutEngine` a persistent interactive overlay in the long-running daemon.

---

### 3.2 Connecting OverviewLayoutEngine to Live Active Windows

When Mission Control overview is invoked (via trackpad swipe-up, hotkey, or CLI message):
1. **Query Managed Windows**:
   - Obtain all active, manageable windows from `dwindleEngine.tree(for: currentSpace)` or across all spaces using `OmniBridge_CopySpacesForWindows`.
   - Query each window's current live resting frame on the desktop (`closedFrame`).
2. **Populate Overview Engine**:
   ```swift
   overviewEngine.removeAll()
   overviewEngine.setDisplayBounds(primaryScreen.frame)
   for window in activeManagedWindows {
       overviewEngine.registerWindow(
           windowID: window.id,
           closedFrame: window.bounds,
           title: window.title ?? "",
           appName: window.appName ?? ""
       )
   }
   overviewEngine.openOverview()
   ```
3. **Grid Layout Computation (`OverviewLayoutEngine.swift:163-260`)**:
   - The engine partitions the usable display bounds (excluding top `spacesBarHeight` of 80pt and margins).
   - Computes optimal row $\times$ column matrix matching window count:
     - 2 windows: $2 \times 1$
     - 3 windows: $3 \times 1$
     - 4 windows: $2 \times 2$
     - 5–6 windows: $3 \times 2$
     - 7–8 windows: $4 \times 2$
     - 9 windows: $3 \times 3$
   - Computes each window's unoccluded `openFrame` using **aspect-fit centering** within its assigned grid cell.

---

### 3.3 Dual-Rate Spring Settling & Animation Coordination

During overview transition:
- Windows interpolate smoothly between `closedFrame` and `openFrame`:
  $$\mathbf{r}(t) = \mathbf{r}_{\text{closed}} + p(t) \cdot (\mathbf{r}_{\text{open}} - \mathbf{r}_{\text{closed}})$$
- **Dual-Rate Dynamic Invariant**:
  - Main Window Spring: $T_{\text{response}} = 0.250\text{s}$, $\zeta = 1.0$ (critical damping).
  - Spaces Bar Exit Spring: $T_{\text{response}} = 0.125\text{s}$ ($2\times$ faster collapse, clearing top screen margin in $\sim0.20\text{s}$).
- In `CompositorAnimationLoop.step(dt:)`:
  When `overviewEngine.isOverviewActive` is true, window frames from `overviewResult.frames` take precedence and are dispatched to WindowServer via `setLockedBounds`.

---

### 3.4 Interactive Window Selection & Focus Restoration

To exit overview mode and activate a chosen window, three interactive selection channels must be supported:

```
                  ┌────────────────────────────────────────────────────┐
                  │          Overview Mode Active (Grid Rendered)      │
                  └─────────────────────────┬──────────────────────────┘
                                            │
               ┌────────────────────────────┼────────────────────────────┐
               │                            │                            │
               ▼                            ▼                            ▼
      [Mouse Click Event]          [Keyboard Navigation]        [Gesture Release]
   - Event tap intercepts       - Arrow keys move selection   - Swipe down past
     kCGEventLeftMouseDown        border highlight              hysteresis threshold
   - Point hit-test against     - Return / Space selects      - Velocity v0 seeds
     current window frames        highlighted window            closing spring
   - Discards event from apps   - Escape cancels to previous
               │                            │                            │
               └────────────────────────────┼────────────────────────────┘
                                            │
                                            ▼
                          ┌───────────────────────────────────┐
                          │    Execute Selected Window Exit   │
                          ├───────────────────────────────────┤
                          │ 1. Trigger closeOverview()        │
                          │ 2. SLSOrderWindow(wid, orderAbove)│
                          │ 3. Focus AXUIElement / NSRunningApp│
                          │ 4. Update DwindleTree focused leaf│
                          │ 5. Lock HardwareBorder to window  │
                          └───────────────────────────────────┘
```

#### Selection Handler Implementation Recipe
```swift
public func handleOverviewClick(at screenPoint: CGPoint) -> Bool {
    guard overviewEngine.isOverviewActive else { return false }

    // Hit-test against current overview window frames
    for (wid, item) in overviewEngine.allWindows {
        guard let currentFrame = overviewEngine.currentFrame(for: wid) else { continue }
        if currentFrame.contains(screenPoint) {
            // Selected window found!
            selectAndFocusWindow(wid: wid)
            return true // Consume click event
        }
    }

    // Check if clicked Spaces Bar thumbnail
    if overviewEngine.spacesBarFrame.contains(screenPoint) {
        // Switch to clicked space and close
        return true
    }

    // Clicked empty background: close overview without changing focused window
    overviewEngine.closeOverview()
    return true
}

private func selectAndFocusWindow(wid: UInt32) {
    // 1. Initiate animated overview close
    overviewEngine.closeOverview()

    // 2. Order window above all siblings in WindowServer
    OmniBridge_TransactionOrderWindow(nil, wid, kDockBridgeOrderAbove, 0)

    // 3. Switch application focus
    if let pid = getWindowPID(wid) {
        let app = NSRunningApplication(processIdentifier: pid)
        app?.activate(options: [.activateIgnoringOtherApps])
    }

    // 4. Update Dwindle Tree focus & UI borders
    dwindleEngine.tree(for: activeSpace).focusedWindowID = wid
    borderManager?.focusWindow(id: wid, animated: true)
}
```

---

## 4. Requirement R5: Watchdog Exponential Backoff & Fault Resilience

### 4.1 Forensic Analysis of Current Watchdog Loop

In `Sources/OmniCore/WatchdogSupervisor.swift:334-352`:
```swift
// Abnormal termination: Step 1. Recover Mach Ports
let machStatus = FailSafeRecovery.recoverMachPort(config.serviceName)
recoveryHistory.append(.machPortsRecovered(success: machStatus == KERN_SUCCESS))

// Step 2. Check auto-restart eligibility
if config.autoRestart && !isShuttingDown {
    let now = Date()
    pruneOldRestartTimestamps(relativeTo: now)

    if restartTimestamps.count < config.maxRestarts {
        restartTimestamps.append(now)
        let attempt = restartTimestamps.count

        do {
            let newProc = try spawnDaemon()
            recoveryHistory.append(.restarted(pid: newProc.processIdentifier, attempt: attempt))
            return true
        } catch {
            // If spawning failed, drop to dock restoration
        }
    } else {
        recoveryHistory.append(.exhaustedRetries(totalAttempts: restartTimestamps.count))
    }
}

// Step 3. Restore Apple Dock if needed
if config.restoreDockOnAbnormalExit {
    let restored = FailSafeRecovery.restoreAppleDock(scriptPath: config.dockScriptPath, dryRun: config.dryRun)
    recoveryHistory.append(.restoredDock(success: restored))
}
```

#### Identified Deficits:
1. **Zero Delay (Tight Loop Crash Starvation)**: `spawnDaemon()` is invoked instantaneously upon termination. If `omniblackd` encounters an early fatal trap (e.g. SIP entitlement denial), all `maxRestarts` (3) occur within $<5\text{ms}$, triggering instant Dock fallback without allowing transient conditions to resolve.
2. **Missing Configuration Knobs**: `WatchdogConfig` lacks parameters for `initialBackoffSeconds`, `backoffMultiplier`, and `maxBackoffSeconds`.
3. **Uncalled Dead-Name Port Deallocation**: `OmniBridge.c:705-773` exports `OmniBridge_RequestDeadNameNotification` and `OmniBridge_ReceiveDeadNameNotification`, but they are **never referenced in Swift**.

---

### 4.2 Mathematical Model & Architecture of Exponential Backoff

To prevent CPU starvation loops during rapid crashes:
$$t_{\text{backoff}}(n) = \min\left(t_{\text{max}}, t_{\text{initial}} \cdot \gamma^{n-1}\right)$$
Where:
- $n \in \{1, 2, 3, \dots, N\}$ is the restart attempt index.
- $t_{\text{initial}} = 1.0\text{s}$ (base delay).
- $\gamma = 2.0$ (exponential multiplier).
- $t_{\text{max}} = 8.0\text{s}$ (maximum delay ceiling).

#### Restart Delay Progression Table
| Crash Event | Consecutive Restarts ($n$) | Backoff Formula | Sleep Duration ($t_{\text{backoff}}$) | Action Following Sleep |
| :---: | :---: | :---: | :---: | :--- |
| **Crash 1** | 1 | $\min(8.0, 1.0 \cdot 2^0)$ | **1.0 s** | Respawn `omniblackd` (Attempt 1/3) |
| **Crash 2** | 2 | $\min(8.0, 1.0 \cdot 2^1)$ | **2.0 s** | Respawn `omniblackd` (Attempt 2/3) |
| **Crash 3** | 3 | $\min(8.0, 1.0 \cdot 2^2)$ | **4.0 s** | Respawn `omniblackd` (Attempt 3/3) |
| **Crash 4** | 4 | Exceeds `maxRestarts` | **0.0 s** | **Budget Exhausted**: Abort loop, trigger Apple Dock restoration |

#### Asynchronous Backoff Integration in `WatchdogSupervisor Actor`
```swift
if config.autoRestart && !isShuttingDown {
    let now = Date()
    pruneOldRestartTimestamps(relativeTo: now)

    if restartTimestamps.count < config.maxRestarts {
        restartTimestamps.append(now)
        let attempt = restartTimestamps.count

        // Calculate exponential backoff delay
        let delay = min(
            config.maxBackoffSeconds,
            config.initialBackoffSeconds * pow(config.backoffMultiplier, Double(attempt - 1))
        )

        print("[Watchdog] Abnormal exit detected. Backing off for \(String(format: "%.1f", delay))s before restart (attempt \(attempt)/\(config.maxRestarts))...")

        // Asynchronous sleep respecting cancellation
        do {
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        } catch {
            print("[Watchdog] Backoff sleep interrupted by shutdown.")
            return false
        }

        guard !isShuttingDown else { return false }

        do {
            let newProc = try spawnDaemon()
            recoveryHistory.append(.restarted(pid: newProc.processIdentifier, attempt: attempt))
            return true
        } catch {
            print("[-] Failed to spawn replacement daemon: \(error)")
        }
    } else {
        print("[!] Watchdog auto-restart budget exhausted (\(restartTimestamps.count) crashes within \(config.restartWindowSeconds)s).")
        recoveryHistory.append(.exhaustedRetries(totalAttempts: restartTimestamps.count))
    }
}
```

---

### 4.3 Dead-Name Port Deallocation & Mach Namespace Cleanup

When `omniblackd` terminates abnormally:
1. **Mach Port State in Darwin Kernel**:
   - The daemon's receive rights to `com.apple.dock.server` are destroyed.
   - Any external tasks holding send rights to `com.apple.dock.server` find their send rights transformed into `MACH_PORT_DEAD_NAME`.
   - The bootstrap server (`launchd`) maintains the registered service name. If a replacement daemon tries to call `bootstrap_check_in`, it fails with `BOOTSTRAP_NOT_PRIVILEGED` or `BOOTSTRAP_SERVICE_ACTIVE`.
2. **Dead-Name Notification Flow**:
   - During daemon supervision, `omniblack-watchdog` allocates a notification port (`OmniBridge_AllocateReceivePort`).
   - Requests a dead name notification on the daemon's Mach service port:
     ```swift
     var targetPort: mach_port_t = MACH_PORT_NULL
     let kr = OmniBridge_LookUpMachPort(config.serviceName, &targetPort)
     if kr == KERN_SUCCESS && targetPort != MACH_PORT_NULL {
         var previous: mach_port_t = MACH_PORT_NULL
         _ = OmniBridge_RequestDeadNameNotification(targetPort, notifyPort, &previous)
     }
     ```
   - When the daemon dies, the kernel immediately delivers `MACH_NOTIFY_DEAD_NAME` to `notifyPort`.
3. **Dead-Name Deallocation Sequence**:
   - `OmniBridge_ReceiveDeadNameNotification(notifyPort, 50, &deadPort)` receives the kernel message.
   - The dead name right is explicitly relinquished:
     ```c
     mach_port_mod_refs(mach_task_self(), deadPort, MACH_PORT_RIGHT_DEAD_NAME, -1);
     ```
   - `FailSafeRecovery.recoverMachPort(config.serviceName)` looks up any stale bootstrap registrations and deallocates them.
   - **Result**: The Mach bootstrap namespace is cleanly scrubbed before either respawning `omniblackd` or invoking Apple `Dock.app` fallback.

---

## 5. Concrete Implementation Plan & Code Recipes

### 5.1 Plan for `Sources/omniblackd/main.swift`

1. **CLI Flag Additions**:
   Add `--no-tiling` (to disable Dwindle engine if running in shell-only mode).
2. **Instantiate DwindleLayoutEngine**:
   ```swift
   let dwindleEngine = DwindleLayoutEngine(settings: .default)
   ```
3. **Configure Screen Boundaries**:
   For each screen in `NSScreen.screens`:
   ```swift
   let topMargin: CGFloat = config.enableStatusBar ? 32.0 : 25.0
   let usableRect = CGRect(
       x: screen.frame.origin.x,
       y: screen.frame.origin.y + (screen == NSScreen.screens.first ? topMargin : 0),
       width: screen.frame.width,
       height: screen.frame.height - (screen == NSScreen.screens.first ? topMargin : 0)
   )
   dwindleEngine.setDisplayArea(usableRect, for: screen.displayID)
   dwindleEngine.setActiveWorkspace(activeSpaceID, for: screen.displayID)
   ```
4. **Discover Initial On-Screen Windows**:
   Run `discoverInitialWindows(engine: dwindleEngine, connection: connection)`.
5. **Start Window Event Observer**:
   Initialize `WindowManagerCoordinator` to ingest `NSWorkspace`, `AXObserver`, and `CGDisplay` notifications and dispatch `LayoutEvent`s to `dwindleEngine`.
6. **Eliminate Static Overview Demo**:
   Replace lines 298–328 with a live `overviewEngine` registry hooked to hotkeys, gestures, and mouse selection.

---

### 5.2 Plan for `Sources/OmniCore/WatchdogSupervisor.swift`

1. **Update `WatchdogConfig`**:
   Add:
   ```swift
   public var initialBackoffSeconds: TimeInterval
   public var backoffMultiplier: Double
   public var maxBackoffSeconds: TimeInterval
   ```
   Defaults: `initialBackoffSeconds = 1.0`, `backoffMultiplier = 2.0`, `maxBackoffSeconds = 8.0`.
2. **Update `handleTermination`**:
   Incorporate dead-name port deallocation via `OmniBridge_ReceiveDeadNameNotification` and `OmniBridge_RecoverMachPort`.
   Incorporate asynchronous `Task.sleep` with exponential backoff before `spawnDaemon()`.
3. **Add Dedicated Unit & Integration Tests**:
   Verify exponential backoff progression ($1.0\text{s} \to 2.0\text{s} \to 4.0\text{s}$) and dead name deallocation in `Phase5IntegrationTests.swift`.

---

## 6. Verification Method & Success Criteria

| Milestone | Independent Verification Command | Expected Observable Result |
| :--- | :--- | :--- |
| **Clean Concurrency Compilation** | `swift build -c release` | Zero compiler warnings under `-strict-concurrency=complete`. |
| **Existing Suite Regression Check** | `swift test` | 94/94 existing tests pass cleanly in $<0.25\text{s}$. |
| **Backoff Timing Verification** | `swift test --filter WatchdogSupervisorBackoff` | Consecutive abnormal exits execute with measured delays: $\Delta t_1 \in [0.9s, 1.2s]$, $\Delta t_2 \in [1.9s, 2.2s]$. |
| **Dead-Name Deallocation Check** | `swift test --filter DeadNamePortRecovery` | Stale Mach send/dead-name rights drop reference counts to 0; bootstrap lookup returns clean state. |
| **Live Tiling Discovery Test** | Run `omniblackd --check-env` and inspect logged window count | Correctly identifies and logs manageably tiled application windows. |
| **Overview Interactive Test** | Invoke overview mode with active windows | Overview organizes live windows into unoccluded grid without hardcoded mocks or premature exit. |

---
**Report compiled and verified by `teamwork_preview_explorer_survey_3`**.
