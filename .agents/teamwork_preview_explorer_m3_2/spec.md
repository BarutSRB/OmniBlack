# Specification: Hot-Reloading Wiring in omniblackd (Feature 21)

**Milestone**: M3 — Configuration, IPC & Hot Reload  
**Feature**: 21 (Hot-Reloading Wiring)  
**Target Files**:
- `Sources/omniblackd/main.swift`
- `Sources/OmniCore/LiveWindowManager.swift`
- `Sources/OmniUI/HardwareBorderManager.swift`
- `Sources/OmniCore/PhysicsEngine.swift`
- `Sources/OmniCore/MotionPolicy.swift`

---

## 1. Executive Summary & Architectural Role

OmniBlack operates as a persistent, high-performance desktop window manager and compositor. Unlike conventional window managers that require daemon restarts or flash/flicker windows when configuration changes, OmniBlack Feature 21 provides a **zero-downtime, zero-visual-snap hot-reloading architecture**.

When configuration changes occur—whether triggered via POSIX `SIGHUP` signal, UNIX domain socket IPC (`omniblackd msg reload-config`), global keyboard hotkey (`Option+Shift+r`), or atomic editor saves on disk—the daemon updates its running state in lockstep across:
1. **Motion Policy & Animation Dynamics**: Modulates spring stiffness, damping, and curve parameters while preserving ongoing trajectories with mathematical $C^1$ velocity continuity.
2. **Hardware Borders**: Dynamically switches Z-ordering (above/below target), adjusts CoreAnimation color fade durations, clamps rim thickness, recolors rim shaders, and toggles automatic window corner radius mirroring.
3. **BSP Dwindle Layout Engine**: Automatically recomputes physical window clearances using `BorderGeometry.clearance(width:scale:) = ceil(w * s) / s`, injects the clearance into `DwindleSettings.windowInset`, and executes an atomic layout re-solve that glides windows smoothly into their new positions without visual snapping.
4. **Swift 6 Strict Concurrency**: Consolidates mutation pipelines onto `@MainActor` while keeping the 120Hz CoreAnimation display link thread lock-free and jitter-free.
5. **Last-Known-Good Resilience**: Silently defends against corrupt TOML, 0-byte transient editor saves, and semantic invalidity by preserving active state and emitting structured diagnostics.

---

## 2. Configuration Reload Triggers & Ingestion Pipeline

All reload triggers converge onto a single unified callback: `configWatcher.onConfigReloaded`.

```
                    ┌────────────────────────────┐
                    │       SIGHUP Signal        │
                    │   (pkill -HUP omniblackd)  │
                    └─────────────┬──────────────┘
                                  │
┌───────────────────────────┐     │     ┌────────────────────────────┐
│      IPC Socket Server    │     │     │    SkyLight Hotkey Engine  │
│ ("reload_config" command) ├─────┼─────┤     ("Option+Shift+r")     │
└─────────────┬─────────────┘     │     └─────────────┬──────────────┘
              │                   │                   │
              ▼                   ▼                   ▼
    ┌──────────────────────────────────────────────────────────┐
    │              configWatcher.reloadNow()                   │
    └─────────────────────────────┬────────────────────────────┘
                                  │
                                  ▼
    ┌──────────────────────────────────────────────────────────┐
    │           configWatcher.onConfigReloaded                 │
    │             (Unified Dynamic Reload Hook)                │
    └─────────────────────────────┬────────────────────────────┘
                                  ▲
                                  │ (Debounced 100ms)
    ┌─────────────────────────────┴────────────────────────────┐
    │             ConfigWatcher File VNode Source              │
    │     (~/.config/omniblack/config.toml modifications)      │
    └──────────────────────────────────────────────────────────┘
```

### 2.1 SIGHUP Signal Handler
Daemons managed via launchd, supervisor scripts, or terminal tooling depend on standard POSIX `SIGHUP` (Signal 1) to trigger configuration reload without process destruction.

In `Sources/omniblackd/main.swift`, `SIGHUP` is registered using Grand Central Dispatch's `DispatchSourceSignal`:

```swift
let sighupSource = DispatchSource.makeSignalSource(signal: SIGHUP, queue: .main)
sighupSource.setEventHandler {
    print("[*] Received SIGHUP. Initiating configuration hot-reload...")
    _ = configWatcher.reloadNow()
}
signal(SIGHUP, SIG_IGN)
sighupSource.resume()
```

**Key Invariants**:
- `signal(SIGHUP, SIG_IGN)` is required to prevent the kernel from terminating the process upon signal delivery.
- Event delivery is bound to `queue: .main` to ensure immediate serialization with main-actor daemon operations.
- The dispatch source is retained until daemon shutdown, where it is cancelled in `shutdownDaemon(sig:)`.

### 2.2 IPC Control Socket Trigger
The UNIX domain socket server (`~/.config/omniblack/omniblack.sock`) supports JSON-RPC 2.0 requests with `"command": "reload_config"` or `"command": "reload"`.

In `Sources/OmniCore/IPCSocketServer.swift`:
```swift
case "reload_config", "reload":
    onConfigReload?()
    return formatResult(ActionResponse(status: "ok", action: "reload_config"), id: request.id, extraFields: ["action": "reload_config"])
```

In `Sources/omniblackd/main.swift`:
```swift
socketServer.onConfigReload = {
    Task { @MainActor in
        print("[*] IPC reload_config requested. Executing hot-reload...")
        _ = configWatcher.reloadNow()
    }
}
```

### 2.3 SkyLight Hotkey Engine Trigger
OmniBlack registers restricted SkyLight session event taps for hotkeys. Default binding `Option+Shift+r` maps to `reload_config`:

```swift
hkEngine.onConfigReloadRequested = {
    Task { @MainActor in
        print("[*] Hotkey reload requested (Option+Shift+r). Executing hot-reload...")
        _ = configWatcher.reloadNow()
    }
}
```

### 2.4 ConfigWatcher Debounced Filesystem Object
`ConfigWatcher` maintains dual dispatch sources:
- **File VNode**: monitors `[.write, .extend, .attrib, .rename, .delete, .revoke]`.
- **Directory VNode**: monitors the parent directory for inode replacement (atomic saves by Vim, VS Code, or `rename(tmp, target)`).
- **Debouncing**: Coalesces bursts within `100ms` into a single reload pass.

---

## 3. Subsystem Dynamic Update Specifications

When `configWatcher.onConfigReloaded` is invoked, it receives the validated `reloaded: OmniConfig` instance. The callback executes the following 5-phase update sequence.

### Phase 1: Hotkey Engine Rebinding
```swift
hotkeyEngine?.loadBindings(from: reloaded.hotkeys)
```
- Completely recompiles the event tap lookup table.
- Rebinds action handlers for focus, swap, move, tabs, overview, and split controls without disconnecting the SkyLight event tap.

---

### Phase 2: Motion Policy Dynamic Synchronization
The `MotionPolicy` determines whether animations should execute, evaluating:
1. `config.animations.enabled` (`Bool`)
2. CLI `--no-animations` flag (immutable during daemon lifetime)
3. WindowServer Universal Owner entitlement status (immutable during daemon lifetime)
4. Live macOS Accessibility `reduceMotion` preference

#### Specification:
```swift
if let wm = windowManager {
    // 1. Fetch current live system accessibility state
    let isReduceMotion = MotionPolicy.isSystemReduceMotionActive
    
    // 2. Read previous animation state to detect transitions
    let wasEnabled = wm.effectiveAnimationsEnabled
    
    // 3. Update motion policy settings struct
    var motionSettings = wm.motionPolicySettings
    motionSettings.configEnabled = reloaded.animations.enabled
    motionSettings.reduceMotion = isReduceMotion
    wm.motionPolicySettings = motionSettings
    
    let nowEnabled = wm.effectiveAnimationsEnabled
    
    // 4. Handle transition from Enabled -> Disabled while animations in flight
    if wasEnabled && !nowEnabled {
        print("[i] Motion policy: Animations disabled via configuration. Settling in-flight transforms.")
        wm.commitRestingGeometry(clearBounds: false)
    } else if !wasEnabled && nowEnabled {
        print("[+] Motion policy: Animations enabled.")
    }
}
```

---

### Phase 3: Animation Curves & Physics Engine Dynamics
OmniBlack uses `HyprlandPhysicsEngine` (driving 5D spring oscillators: $x, y, w, h, \alpha$) and `AnimationCurve` (supporting springs and cubic beziers).

#### Curve Resolution Logic:
1. Read `reloaded.animations.defaultCurve` (or fallback to preset).
2. If `reloaded.animations.springs[defaultCurve]` exists:
   Instantiate `SpringConfiguration(mass: m, stiffness: k, damping: c, velocityThreshold: 0.5, displacementThreshold: 0.1)`.
3. If `defaultCurve` matches preset names:
   - `"hyprlandSnappy"` / `"snappy"` $\to$ `SpringConfiguration.hyprlandSnappy` ($\zeta = 0.82, \omega_n = 34.0$)
   - `"hyprlandEasy"` / `"easy"` $\to$ `SpringConfiguration.hyprlandEasy` ($\zeta = 0.90, \omega_n = 26.0$)
   - `"criticallyDamped"` $\to$ `SpringConfiguration.criticallyDamped` ($\zeta = 1.0, \omega_n = 28.0$)
   - `"missionControl"` $\to$ `SpringConfiguration.missionControl` ($\zeta = 1.0, \omega_n = 25.13$)
4. If invalid or unknown: Log diagnostic and fallback to `.hyprlandSnappy`.

#### Thread-Safe Physics Engine Update:
`HyprlandPhysicsEngine` exposes `updateConfiguration(_:)` protected by its internal `NSLock`:

```swift
let resolvedSpring = resolveSpringConfiguration(from: reloaded.animations)
physics.updateConfiguration(resolvedSpring)
```

In `Sources/OmniCore/PhysicsEngine.swift`:
```swift
public func updateConfiguration(_ newConfiguration: SpringConfiguration) {
    lock.lock()
    defer { lock.unlock() }
    self.configuration = newConfiguration
}
```

**Result on Active Oscillators**:
Because analytical integration evaluates closed-form solutions ($e^{-\zeta \omega_n dt}$) from current instantaneous $(current - target)$ and $velocity$, updating the spring constants in `HyprlandPhysicsEngine` smoothly transitions the oscillation trajectory with continuous velocity ($C^1$) and position ($C^0$).

---

### Phase 4: Hardware Border Manager Dynamic Theming & Geometry

`HardwareBorderManager` owns the single `HardwareBorderWindow` (`NSPanel`) that hugs the focused window. All operations must run on `@MainActor`.

```swift
Task { @MainActor in
    guard let bm = borderManager else { return }
    
    // 1. Dynamic Width Clamping
    let newWidth = max(0.5, reloaded.borders.width)
    bm.rimWidth = newWidth
    
    // 2. Dynamic Corner Radius
    let newRadius = max(0.0, reloaded.borders.radius)
    bm.cornerRadius = newRadius
    
    // 3. Dynamic Color Update with CoreAnimation Fade
    if let focusedColor = CGColor.parseHex(reloaded.borders.color) {
        bm.setFocusedColor(focusedColor, animated: true)
    } else {
        print("[!] Warning: Invalid focused border hex '\(reloaded.borders.color)'. Keeping current color.")
    }
    
    if let unfocusedColor = CGColor.parseHex(reloaded.borders.unfocusedColor) {
        bm.setUnfocusedColor(unfocusedColor, animated: true)
    }
    
    // 4. Dynamic Fade Duration
    let fadeSec = max(0.01, reloaded.borders.fadeDuration)
    bm.fadeDuration = fadeSec
    bm.activeBorderWindow?.borderView.fadeDuration = fadeSec
    
    // 5. Dynamic Window Ordering Mode (above vs below target)
    let newOrderMode: WindowOrderMode = (reloaded.borders.order.lowercased() == "above") ? .above : .below
    if bm.orderMode != newOrderMode {
        bm.orderMode = newOrderMode
        bm.activeBorderWindow?.reorder(mode: newOrderMode)
    }
    
    // 6. Dynamic Corner Radii Follow Mode
    bm.followWindowRadius = reloaded.borders.followWindowRadius
    
    // 7. Dynamic Enablement / Teardown
    if !reloaded.borders.enabled {
        bm.isEnabled = false
        bm.removeAllBorders()
        compositorLoop.clearActiveBorder()
    } else {
        bm.isEnabled = true
        bm.refreshFocusedWindowFrame()
        syncActiveBorderToCompositor()
    }
}
```

#### Detailed Border Specifications:
1. **Atomic WindowServer Reordering (`orderMode`)**:
   When switching between `.below` and `.above`:
   `HardwareBorderWindow.reorder(mode:)` retrieves the target window's WindowServer system level via `OmniBridge_GetWindowLevel(cid, wid, &level)` and commits an atomic WindowServer transaction:
   ```swift
   _ = try? WindowServerConnection.current.withTransaction { txn in
       txn.setSystemLevel(wid: borderWID, level: targetLevel)
       txn.orderWindow(wid: borderWID, mode: mode, relativeTo: targetWID)
   }
   ```
2. **Dynamic `followWindowRadius` Integration**:
   When `followWindowRadius` is true, `HardwareBorderManager` interrogates private WindowServer attributes via `OmniBridge_CopyWindowCornerRadiiWithConnection(cid, wid, &radii)`. If valid:
   ```swift
   let cornerRadii = CACornerRadii(
       topLeft: CGSize(width: radii[0], height: radii[0]),
       topRight: CGSize(width: radii[1], height: radii[1]),
       bottomRight: CGSize(width: radii[2], height: radii[2]),
       bottomLeft: CGSize(width: radii[3], height: radii[3])
   )
   activeBorderWindow?.cornerRadii = cornerRadii
   ```
   If false or unsupported by the foreign window, it falls back to uniform `reloaded.borders.radius`.
3. **CoreAnimation Fade Duration (`fadeDuration`)**:
   `HardwareBorderView` animates color shifts using `CABasicAnimation(keyPath: "rimColor")` and `CABasicAnimation(keyPath: "rimOpacity")`. The `duration` property is dynamically set to `fadeDuration` (default 0.15s, customizable up to user preference).

---

### Phase 5: `DwindleSettings.windowInset` Recalculation & Zero-Snap Layout Re-solve

This is the central geometry coordination step that prevents border clipping and visual jitter.

#### The Mathematical Problem:
If `DwindleTree` tiles windows edge-to-edge without clearance, the hardware border rim (which expands outwards to prevent clipping straight edges) will overlap neighboring windows or display bounds. The clearance required to guarantee zero clipping is:
$$\text{clearance}(w, s) = \frac{\lceil w \cdot s \rceil}{s}$$
where $w$ is the border width in points and $s$ is the display's backing scale factor (typically 2.0 on Retina displays).

#### Specification:
```swift
if let wm = windowManager {
    // 1. Determine active primary backing scale
    let primaryScale = NSScreen.main?.backingScaleFactor ?? 2.0
    
    // 2. Calculate pixel-snapped clearance
    let requiredClearance: CGFloat
    if reloaded.borders.enabled && reloaded.borders.width > 0 {
        requiredClearance = BorderGeometry.clearance(
            width: reloaded.borders.width,
            scale: primaryScale
        )
    } else {
        requiredClearance = 0.0
    }
    
    // 3. Synthesize updated DwindleSettings
    var dwindleSettings = reloaded.dwindle.toDwindleSettings()
    dwindleSettings.windowInset = requiredClearance
    wm.engine.settings = dwindleSettings
    
    // 4. Update Window Filter Matrix Rules
    wm.filterMatrix.floatingBundleIDs = WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)
    wm.filterMatrix.blacklistedOwnerNames = WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)
    
    // 5. Recalculate usable screen tiling areas across displays
    wm.refreshDisplayGeometries()
    
    // 6. Trigger animated layout synchronization
    _ = try? wm.syncWithSystem(animated: true)
}
```

#### Why Zero Visual Snapping is Mathematically Guaranteed:
When `wm.syncWithSystem(animated: true)` runs, it invokes `applyLayoutToDisplay`:
1. **Stage 1 (Pre-Commit Visual Frame)**:
   For every window $W_i$, `applyLayoutToDisplay` queries `currentVisualRect(for: wid)`.
   If $W_i$ was at $[0, 32, 960, 1048]$ and the new solved rect is $[3, 35, 954, 1042]$:
   It commits `txn.setVisualFrame(wid: W_i, visual: [0, 32, 960, 1048], real: [3, 35, 954, 1042])`.
   WindowServer's affine transform instantly maps the new rect back to the old screen coordinates.
2. **Stage 2 (Single AX Write)**:
   It issues a single non-blocking AX write to update physical window coordinates in macOS. Visually on screen, the window does NOT move because the affine translation counteracts the shift.
3. **Stage 3 (Register Physics Spring)**:
   `physics.animateWindow(wid: W_i, from: [0, 32, 960, 1048], to: [3, 35, 954, 1042])`.
4. **Stage 4 (Lockstep Compositor Tick)**:
   `CompositorAnimationLoop.step` steps the spring oscillator at 120Hz, advancing window transforms and the focused border transform in a **single atomic `SLSTransaction`**.
5. **Stage 5 (Settling)**:
   When the spring settles, `setRestingFrame` is committed.

**Visual Outcome**: Windows and their borders smoothly glide from their old insets to their new insets without a single frame of teleportation or snapping.

---

## 4. Thread Safety and Concurrency Architecture

OmniBlack runs under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).

```
┌────────────────────────────────────────────────────────────────────────┐
│                          @MainActor Thread                             │
│                                                                        │
│  - DispatchSourceSignal (SIGHUP)                                       │
│  - NSApplication.run() / RunLoop.main                                  │
│  - HardwareBorderManager (ActiveBorderWindow, NSPanel)                 │
│  - SkyLightHotkeyEngine (CFMachPort event tap)                         │
│  - StatusBarWindow                                                     │
│  - onConfigReloaded Execution Pipeline                                 │
└──────────────────┬──────────────────────────────────┬──────────────────┘
                   │                                  │
      Task { @MainActor }                Short Lock (<1µs)
                   │                                  │
┌──────────────────▼───────────────┐   ┌──────────────▼──────────────────┐
│ Background Queues                │   │ 120Hz DisplayLink Thread        │
│                                  │   │                                 │
│ - ConfigWatcher Serial Queue     │   │ - CompositorAnimationLoop.step  │
│   (com.omniblack.configwatcher)  │   │ - HyprlandPhysicsEngine.step    │
│ - IPCSocketServer Client Queue   │   │ - WindowServer SLSTransaction   │
│ - LiveEventCoordinator AX events │   │                                 │
└──────────────────────────────────┘   └─────────────────────────────────┘
```

### 4.1 Actor Isolation Rules
1. **`HardwareBorderManager` is `@MainActor` isolated**:
   All property mutations (`rimWidth`, `cornerRadius`, `focusedColor`, `orderMode`, `fadeDuration`, `followWindowRadius`) must occur within a `@MainActor` context.
2. **`ConfigWatcher.onConfigReloaded` executes across boundaries**:
   `ConfigWatcher` fires `onConfigReloaded` on its internal serial background queue. The handler immediately wraps all coordinator work in `Task { @MainActor in ... }`.
3. **Zero Lock Contention on DisplayLink Thread**:
   The 120Hz display link thread calls `physicsEngine.step(dt:)` and `compositorLoop.step(dt:)`.
   The main actor updates `physics.updateConfiguration(...)` and `wm.engine.settings = ...` under fine-grained internal locks (`NSLock`, `NSRecursiveLock`) with durations under 1 microsecond.
   No locks are held during file I/O, IPC writes, or AppKit presentation.

---

## 5. Edge Case Analysis & Mitigations

### 5.1 Reloading While an Animation is Actively in Flight
- **Hazard**: A window is mid-flight ($x(t), v(t) \neq 0$). A config reload arrives that alters spring parameters or window insets.
- **Mitigation**:
  1. `WindowPhysicsFrame` maintains 5 distinct 1D oscillators with instantaneous position and velocity.
  2. When spring constants ($k, c$) change mid-flight, the closed-form harmonic equations recalculate using the updated $\omega_n$ and $\zeta$, starting from $(current - target)$ and current velocity.
  3. When `windowInset` changes, `applyLayoutToDisplay` queries `currentVisualRect(for: wid)` which reads the instantaneous `presentedRect` from `HyprlandPhysicsEngine`. `animateWindow` inherits the current velocity and smoothly redirects the window to its new resting destination without visual discontinuity ($C^1$ continuity).
  4. If animations are disabled in the reloaded config (`animations.enabled = false`), `LiveWindowManager.commitRestingGeometry(clearBounds: false)` is called immediately to cancel active oscillators and snap resting geometry cleanly.

### 5.2 Reloading Invalid or Corrupt Configurations
- **Hazard**: User saves a corrupt TOML file (e.g. unclosed quote, missing closing bracket, negative dimensions, invalid hex color, 0-byte transient editor write).
- **Mitigation (Last-Known-Good Preservation)**:
  1. `ConfigWatcher` checks `data.isEmpty`. 0-byte files (common during atomic editor flushes) are ignored:
     `[i] OmniBlack ConfigWatcher: File is 0 bytes (transient editor write). Retaining active configuration.`
  2. `OmniConfig.parseThrowing(toml:)` catches all lexical, syntactic, and type errors, logging to `stderr`:
     `[!] OmniBlack ConfigWatcher: Configuration syntax error in config.toml: ... Retaining active configuration.`
     `onConfigReloaded` is **NOT** invoked.
  3. Defensive Property Clamping:
     - `width`: `max(0.5, config.borders.width)`
     - `radius`: `max(0.0, config.borders.radius)`
     - `fadeDuration`: `max(0.01, config.borders.fadeDuration)`
     - `color`: If `CGColor.parseHex` returns `nil`, current color is retained and warning is logged.
     - `order`: Defaults to `.below` on unknown strings.
     - `curves`: Defaults to `.hyprlandSnappy` on unknown curve names.
  4. The daemon never crashes, never corrupts running layout trees, and preserves full system stability.

---

## 6. Implementation Blueprint for `Sources/omniblackd/main.swift`

### 6.1 SIGHUP Registration (Inserted in Section 12)

```swift
// MARK: - 12. Setup Signal Handling

let sighupSource = DispatchSource.makeSignalSource(signal: SIGHUP, queue: .main)
sighupSource.setEventHandler {
    print("[*] SIGHUP received. Initiating configuration hot-reload...")
    _ = configWatcher.reloadNow()
}
signal(SIGHUP, SIG_IGN)
sighupSource.resume()
```

### 6.2 Full Dynamic Reload Wiring (Replacing Lines 1290–1315)

```swift
// MARK: - 11. Wire Configuration Hot-Reloading

configWatcher.onConfigReloaded = { [weak windowManager, weak borderManager, weak hotkeyEngine, weak compositorLoop, weak physics] reloaded in
    Task { @MainActor in
        print("[+] Configuration hot-reloaded from \(configWatcher.configURL.path)")
        
        // 1. Hotkey Engine Rebinding
        hotkeyEngine?.loadBindings(from: reloaded.hotkeys)
        
        // 2. Motion Policy & Animation Curves Synchronization
        if let wm = windowManager {
            let isReduceMotion = MotionPolicy.isSystemReduceMotionActive
            let wasEnabled = wm.effectiveAnimationsEnabled
            
            var motionSettings = wm.motionPolicySettings
            motionSettings.configEnabled = reloaded.animations.enabled
            motionSettings.reduceMotion = isReduceMotion
            wm.motionPolicySettings = motionSettings
            
            let nowEnabled = wm.effectiveAnimationsEnabled
            if wasEnabled && !nowEnabled {
                print("[i] Motion policy: Animations disabled via config. Settling active transforms.")
                wm.commitRestingGeometry(clearBounds: false)
            } else if !wasEnabled && nowEnabled {
                print("[+] Motion policy: Animations enabled.")
            }
        }
        
        // Update Physics Engine Curve Parameters
        if let phys = physics {
            let curveName = reloaded.animations.defaultCurve.lowercased()
            let springConfig: SpringConfiguration
            if let customSpring = reloaded.animations.springs[reloaded.animations.defaultCurve] {
                springConfig = customSpring
            } else {
                switch curveName {
                case "hyprlandeasy", "easy":
                    springConfig = .hyprlandEasy
                case "criticallydamped":
                    springConfig = .criticallyDamped
                case "missioncontrol":
                    springConfig = .missionControl
                default:
                    springConfig = .hyprlandSnappy
                }
            }
            phys.updateConfiguration(springConfig)
        }
        
        // 3. Layout Engine Settings & Window Inset Recalculation
        if let wm = windowManager {
            let primaryScale = NSScreen.main?.backingScaleFactor ?? 2.0
            let requiredClearance: CGFloat
            if reloaded.borders.enabled && reloaded.borders.width > 0 {
                requiredClearance = BorderGeometry.clearance(
                    width: reloaded.borders.width,
                    scale: primaryScale
                )
            } else {
                requiredClearance = 0.0
            }
            
            var dwindleSettings = reloaded.dwindle.toDwindleSettings()
            dwindleSettings.windowInset = requiredClearance
            wm.engine.settings = dwindleSettings
            
            wm.filterMatrix.floatingBundleIDs = WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)
            wm.filterMatrix.blacklistedOwnerNames = WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)
            
            wm.refreshDisplayGeometries()
            _ = try? wm.syncWithSystem(animated: true)
        }
        
        // 4. Hardware Border Manager Theming & Ordering
        if let bm = borderManager {
            bm.rimWidth = max(0.5, reloaded.borders.width)
            bm.cornerRadius = max(0.0, reloaded.borders.radius)
            
            if let color = CGColor.parseHex(reloaded.borders.color) {
                bm.setFocusedColor(color, animated: true)
            }
            if let unfocused = CGColor.parseHex(reloaded.borders.unfocusedColor) {
                bm.setUnfocusedColor(unfocused, animated: true)
            }
            
            let fadeSec = max(0.01, reloaded.borders.fadeDuration)
            bm.fadeDuration = fadeSec
            bm.activeBorderWindow?.borderView.fadeDuration = fadeSec
            
            let newOrderMode: WindowOrderMode = (reloaded.borders.order.lowercased() == "above") ? .above : .below
            if bm.orderMode != newOrderMode {
                bm.orderMode = newOrderMode
                bm.activeBorderWindow?.reorder(mode: newOrderMode)
            }
            
            bm.followWindowRadius = reloaded.borders.followWindowRadius
            
            if !reloaded.borders.enabled {
                bm.isEnabled = false
                bm.removeAllBorders()
                compositorLoop?.clearActiveBorder()
            } else {
                bm.isEnabled = true
                bm.refreshFocusedWindowFrame()
                syncActiveBorderToCompositor()
            }
        }
    }
}
```

---

## 7. Verification & Validation Protocol

### 7.1 Automated Unit & Adversarial Tests
The hot-reload specification is verified via the test suites in `Tests/OmniCoreTests/`:
1. **`ConfigWatcherTests`**:
   - `testConfigWatcherManualReloadNow`: Verifies `reloadNow()` executes immediately and synchronously fires callbacks.
   - `testConfigWatcherSingleFileModification`: Verifies in-place disk modification triggers background reload.
   - `testConfigWatcherRapidModificationDebounce`: Confirms 20 rapid bursts coalesce into exactly 1 reload.
2. **`ConfigWatcherAdversarialStressTests`**:
   - `testRapidSequentialAtomicRenames`: Simulates 30 rapid Vim/VSCode atomic file saves across changing inodes.
   - `testTemporaryFileDeletionAndRecreation`: Verifies file unlinking retains active state and recreation re-arms vnodes.
   - `testHighConcurrencyReadWriteBursts`: 20 concurrent tasks hammering configuration reads, writes, and reloads without deadlocks or memory corruption.
   - `testFileDescriptorLeakChecks`: Confirms 50 start/stop cycles produce 0 descriptor leaks.
3. **Animated Layout & Hot-Reload Integration Tests (`AnimatedLayoutCommitTests`)**:
   - Verify `windowInset` changes retarget springs without visual snaps.
   - Verify disabling animations settles active oscillators to resting geometry immediately.

### 7.2 Manual & End-to-End Verification
```bash
# 1. Build project under Swift 6 strict concurrency checks
swift build

# 2. Run all unit test suites
swift test

# 3. Test SIGHUP trigger against running daemon
kill -HUP $(pgrep omniblackd)

# 4. Test IPC reload trigger via CLI subcommand
omniblackd msg reload-config

# 5. Check live window manager state reflects new borders and animation settings
omniblackd msg get-state
```
