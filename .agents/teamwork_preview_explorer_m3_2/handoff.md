# Handoff Report: Hot-Reloading Wiring Specification (Feature 21)

**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2`  
**Target Milestone**: M3 (Configuration, IPC & Hot Reload)  
**Specification Document**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/spec.md`  

---

## 1. Observation

Direct code-level findings across the OmniBlack codebase:

1. **POSIX Signal Handling in `main.swift` (Lines 1342–1350)**:
   ```swift
   let sigSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
   sigSource.setEventHandler { shutdownDaemon(sig: SIGINT) }
   signal(SIGINT, SIG_IGN)
   sigSource.resume()

   let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
   sigtermSource.setEventHandler { shutdownDaemon(sig: SIGTERM) }
   signal(SIGTERM, SIG_IGN)
   sigtermSource.resume()
   ```
   *Finding*: Only `SIGINT` and `SIGTERM` are currently registered. There is no `SIGHUP` signal source registered in `main.swift`.

2. **IPC Trigger in `IPCSocketServer.swift` (Lines 1025–1027)**:
   ```swift
   case "reload_config", "reload":
       onConfigReload?()
       return formatResult(ActionResponse(status: "ok", action: "reload_config"), id: request.id, extraFields: ["action": "reload_config"])
   ```
   *Finding*: IPC socket already parses `"reload_config"` and `"reload"` and fires `onConfigReload?()`, which `main.swift` (line 1248) connects to `configWatcher.reloadNow()`.

3. **Current Hot-Reloading Callback in `main.swift` (Lines 1290–1315)**:
   ```swift
   // 11. Wire Configuration Hot-Reloading
   configWatcher.onConfigReloaded = { [weak windowManager, weak borderManager, weak hotkeyEngine] reloaded in
       print("[+] Configuration hot-reloaded from \(configWatcher.configURL.path)")
       hotkeyEngine?.loadBindings(from: reloaded.hotkeys)
       if let wm = windowManager {
           wm.engine.settings = reloaded.dwindle.toDwindleSettings()
           wm.filterMatrix.floatingBundleIDs = WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)
           wm.filterMatrix.blacklistedOwnerNames = WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)
           wm.refreshDisplayGeometries()
           _ = try? wm.syncWithSystem(animated: true)
       }
       Task { @MainActor in
           if let bm = borderManager {
               bm.rimWidth = reloaded.borders.width
               bm.cornerRadius = reloaded.borders.radius
               if let color = CGColor.parseHex(reloaded.borders.color) {
                   bm.focusedColor = color
               }
               if !reloaded.borders.enabled {
                   bm.removeAllBorders()
               } else {
                   bm.refreshFocusedWindowFrame()
               }
           }
       }
   }
   ```
   *Finding*:
   - `wm.engine.settings = reloaded.dwindle.toDwindleSettings()` resets `windowInset` to 0.0 because `reloaded.dwindle.toDwindleSettings()` does not compute `BorderGeometry.clearance(width:scale:)`.
   - `motionPolicySettings` is never updated; `config.animations.enabled` is ignored on reload.
   - `HyprlandPhysicsEngine.configuration` is never updated with new spring or curve parameters.
   - `HardwareBorderManager` properties `orderMode`, `fadeDuration`, and `followWindowRadius` are neither updated nor propagated to `activeBorderWindow`.
   - WindowManager updates occur outside `@MainActor` in a closure invoked from a background queue, whereas `borderManager` is wrapped in `Task { @MainActor in }`.

4. **Hardware Border Manager Isolation in `HardwareBorderManager.swift` (Line 9)**:
   ```swift
   @MainActor
   public final class HardwareBorderManager {
   ```
   *Finding*: `HardwareBorderManager` is explicitly isolated to `@MainActor`. All property mutations (`rimWidth`, `cornerRadius`, `focusedColor`, `orderMode`, `fadeDuration`, `followWindowRadius`) and WindowServer panel updates must be executed on `@MainActor`.

5. **Dwindle Layout Engine Clearance in `DwindleLayoutEngine.swift` (Lines 118–122)**:
   ```swift
   public func setWindowInset(rimWidth: CGFloat, backingScale: CGFloat) {
       let clearance = BorderGeometry.clearance(width: rimWidth, scale: backingScale)
       setWindowInset(clearance)
   }
   ```
   *Finding*: Clearance calculation is directly supported via `BorderGeometry.clearance(width:scale:)` which computes `ceil(width * scale) / scale`.

6. **Physics Engine Spring Configuration in `PhysicsEngine.swift` (Lines 158–168 & 364)**:
   `public var configuration: SpringConfiguration` is read inside `step(dt:)` under `lock = NSLock()`.
   *Finding*: Providing an atomic `updateConfiguration(_:)` method on `HyprlandPhysicsEngine` ensures safe dynamic curve updating without data races against the 120Hz display link thread.

---

## 2. Logic Chain

1. **Trigger Ingestion**:
   From Observation 1 & 2, while IPC already invokes `configWatcher.reloadNow()`, `main.swift` lacks a `SIGHUP` signal source. Adding a `DispatchSourceSignal` on `SIGHUP` bound to `queue: .main` with `signal(SIGHUP, SIG_IGN)` provides standard POSIX signal reloading. Both triggers funnel into `configWatcher.reloadNow()`, which triggers `configWatcher.onConfigReloaded`.

2. **Concurrency Consolidation on `@MainActor`**:
   From Observation 4, `HardwareBorderManager` is `@MainActor`. Furthermore, UI elements (`StatusBarWindow`, `syncActiveBorderToCompositor()`) and screen bounds queries (`NSScreen.main`) require `@MainActor`. Wrapping the entirety of `configWatcher.onConfigReloaded` in `Task { @MainActor in ... }` guarantees complete thread safety, avoids interleaving with AppKit events, and prevents data races under Swift 6 strict concurrency.

3. **Physics Engine & Motion Policy Synchronization**:
   From Observation 3 & 6, updating `wm.motionPolicySettings.configEnabled` from `reloaded.animations.enabled` and refreshing `reduceMotion` synchronizes the policy dynamically. When animations transition from Enabled to Disabled, calling `wm.commitRestingGeometry(clearBounds: false)` immediately flushes active springs and commits resting transforms. Updating `physics.configuration` via `updateConfiguration(_:)` allows active oscillators to inherit new stiffness and damping parameters with $C^1$ velocity continuity.

4. **Hardware Border Reordering & Theming**:
   From Observation 3 & 4, adding dynamic updates for `bm.orderMode` (`.above` vs `.below`) allows immediate atomic reordering via `activeBorderWindow?.reorder(mode:)`. Setting `bm.fadeDuration` ensures subsequent color transitions use the user's preferred duration. Updating `bm.followWindowRadius` enables querying live window corner radii via `OmniBridge_CopyWindowCornerRadiiWithConnection`.

5. **Clearance Inset & Zero-Snap Layout Re-solve**:
   From Observation 3 & 5, replacing the raw `toDwindleSettings()` assignment with:
   `let clearance = reloaded.borders.enabled ? BorderGeometry.clearance(width: reloaded.borders.width, scale: primaryScale) : 0.0`
   `dwindleSettings.windowInset = clearance`
   `wm.engine.settings = dwindleSettings`
   triggers `wm.syncWithSystem(animated: true)`. Because `applyLayoutToDisplay` uses the 4-stage pipeline (pre-committing visual transforms, issuing single AX write, and animating via spring physics), changing the inset causes windows to glide smoothly into their new positions with zero visual snapping.

---

## 3. Caveats

- **External Milestone M3 Dependencies**:
  Feature 21 assumes that Feature 20 (`OmniConfig` animation extension: `AnimationConfig`, `BorderConfig.order`, `BorderConfig.follow_window_radius`, `BorderConfig.fade_duration`) will provide these fields in `OmniConfig`. In the specification, fallback defaults (`order: "below"`, `fadeDuration: 0.15`, `followWindowRadius: false`, `defaultCurve: "hyprlandSnappy"`) are defined so that the wiring remains completely robust regardless of parsing variations.
- **Multiple Displays with Heterogeneous Scales**:
  When displays have differing backing scales (e.g. 2x Retina vs 1x external display), `windowInset` in `DwindleSettings` is currently uniform across trees. Using the primary screen's backing scale or max scale factor (`ceil(w * s) / s`) reserves sufficient clearance for all connected displays.

---

## 4. Conclusion

The specification for Feature 21 (Hot-Reloading Wiring in `main.swift`) is complete and fully documented in `spec.md`. It provides:
1. Complete trigger ingestion via `SIGHUP`, IPC `reload_config`, hotkey `Option+Shift+r`, and `ConfigWatcher` file/directory vnodes.
2. Complete dynamic synchronization of `MotionPolicy.Settings`, `AnimationCurve` / `HyprlandPhysicsEngine`, `HardwareBorderManager` (ordering, fade duration, width, colors, radius follow), and `DwindleSettings.windowInset`.
3. Strict Swift 6 actor-isolated concurrency model operating on `@MainActor` without blocking the 120Hz display link thread.
4. Robust edge case defenses guaranteeing $C^1$ velocity continuity during in-flight retargeting and Last-Known-Good preservation on corrupt TOML writes.

---

## 5. Verification Method

To independently verify the implementation once coded:

1. **Build Verification**:
   ```bash
   swift build
   swift build -c release
   ```
   *Expected*: Compiles with 0 errors and 0 warnings under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`.

2. **Automated Test Suites**:
   ```bash
   swift test --filter ConfigWatcherTests
   swift test --filter ConfigWatcherAdversarialStressTests
   swift test --filter AnimatedLayoutCommitTests
   swift test
   ```
   *Expected*: 100% of tests pass, confirming debounced hot-reloads, atomic save inode re-arms, descriptor leak freedom, and zero-snap layout animations.

3. **Signal & IPC End-to-End Verification**:
   - Launch daemon: `./.build/debug/omniblackd`
   - Modify `~/.config/omniblack/config.toml` (e.g. change border width from 2.5 to 5.0 and order to `"above"`).
   - Test SIGHUP: `kill -HUP $(pgrep omniblackd)`
   - Test IPC: `omniblackd msg reload-config`
   - Test state: `omniblackd msg get-state`
   *Invalidation Conditions*: Any crash, descriptor leak, lock deadlock, unhandled SIGHUP process termination, or visual window jump/flicker.
