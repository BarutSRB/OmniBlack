# Handoff Report: Dynamic Animation Styles & Exit Physics Pipeline (Milestone M3, Features 12 & 13)

**Agent**: `teamwork_preview_explorer_m3_gen9_1`  
**Handoff Type**: Hard (Investigation & Architectural Design Complete)  
**Target Milestone**: M3 (Features 12, 13)  
**Date**: 2026-09-22T04:04:30Z  

---

## 1. Observation

1. **`Sources/OmniCore/LiveWindowManager.swift:793-817` (Hardcoded Popin Entrance)**:
   ```swift
   let startW = targetRect.width * 0.87
   let startH = targetRect.height * 0.87
   let startX = targetRect.midX - (startW / 2.0)
   let startY = targetRect.midY - (startH / 2.0)
   let startRect = CGRect(x: startX, y: startY, width: startW, height: startH)

   physics.animateWindow(
       wid: window.id,
       from: startRect,
       to: targetRect,
       fromAlpha: 0.0,
       toAlpha: 1.0
   )
   ```
   *Observation*: Window creation currently hardcodes an 87% popin entrance scale directly in `handleWindowCreated`, lacking support for parameterized styles (`.slide`, `.slideFade`, `.fade`, `.gnomed`, or custom `minPercent`).

2. **`Sources/OmniCore/LiveWindowManager.swift:835-855` (Instant Window Deletion on Destruction)**:
   ```swift
   public func handleWindowDestroyed(
       wid: WindowID,
       workspaceID: UInt64? = nil,
       animated: Bool = true
   ) {
       lock.lock()
       defer { lock.unlock() }

       let managed = trackedWindows.removeValue(forKey: wid)
       windowClassificationCache.removeValue(forKey: wid)
       if focusedWindowID == wid {
           focusedWindowID = nil
       }

       let ws = workspaceID ?? managed?.workspaceID ?? 0
       let did = managed?.displayID ?? 0

       engine.remove(windowID: wid, workspaceID: ws)
       niriEngine.removeWindow(windowID: wid, from: ws)
       applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
   }
   ```
   *Observation*: When a window closes or unmaps, `handleWindowDestroyed` removes the window from `trackedWindows` and layout engines immediately. No exit animation is run, causing the closing window to vanish or snap instantly on macOS WindowServer.

3. **`Sources/OmniCore/PhysicsEngine.swift:76-149, 154-390` (5D Physics Frame & Settle Hooks)**:
   - `WindowPhysicsFrame` maintains 5 spring oscillators: `x`, `y`, `width`, `height`, and `alpha`.
   - `HyprlandPhysicsEngine.animateWindow` supports simultaneous geometry and alpha animations.
   - `HyprlandPhysicsEngine.onSettle(wid:handler:)` invokes settle callbacks outside the internal lock once displacement and velocity drop below settling thresholds (`PhysicsEngine.swift:377-386`).

4. **`Sources/OmniCore/WindowTransaction.swift:49-62, 113-122` & `Sources/OmniBridge/OmniBridge.c:385-393` (Atomic WindowServer Order Out)**:
   ```swift
   public mutating func order(wid: UInt32, mode: WindowOrderMode, relativeTo relWid: UInt32 = 0) { ... }
   ```
   Where `WindowOrderMode.out` has raw value `0`, invoking `OmniBridge_TransactionOrderWindow(txn, wid, 0, 0)` which calls the private symbol `s_fn_SLSTransactionOrderWindow`.

5. **Hyprland Reference Implementation (`/Users/barut/OmniWM/Refrences/Hyprland`)**:
   - `src/desktop/view/animationControllers/WindowAnimationController.cpp:36-121`:
     - `applyPopin`: centered scaling by `minPerc` clamped to $[0.05, 1.0]$.
     - `applyGnomed`: height squashed to 0 at midpoint `pos.y + size.y / 2.0`.
     - `applySlide`: directional edge offset (`top`, `bottom`, `left`, `right`) and `.auto` closest monitor edge calculation comparing distance from window center to monitor bounding box:
       `[mid.y - mon.y, mon.x + mon.w - mid.x, mon.y + mon.h - mid.y, mid.x - mon.x]`.
   - `src/desktop/state/WindowFadeout.cpp:51-103`:
     When a window closes, creates an exit animation (`animateOut()`), animates position, size, and alpha, and destroys upon settling.

6. **Build Baseline**:
   - `swift build` passes with 0 warnings and 0 errors.
   - All tests run cleanly under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).

---

## 2. Logic Chain

1. **Step 1 (Style Abstraction)**: From Observation 1 and 5, window entrance animations are currently hardcoded to 87% popin. To support Hyprland-grade dynamic styles, we need a strongly-typed enum `AnimationStyle` (`.popin(minPercent:)`, `.slide(direction:)`, `.slideFade(direction:)`, `.fade`, `.gnomed`) and `SlideDirection` (`.auto`, `.top`, `.bottom`, `.left`, `.right`).
2. **Step 2 (Geometry Resolution)**: From Observation 5, computing entrance and exit states requires a dedicated `WindowAnimationGeometry` engine that:
   - Resolves `.auto` to the nearest monitor edge by evaluating the 4 Manhattan distances from the window midpoint to the monitor bounds.
   - Computes `(initialRect, targetRect, initialAlpha, targetAlpha)` for entrances (`makeEntrance`) and exits (`makeExit`).
3. **Step 3 (Dying Window State)**: From Observation 2, window unmapping currently causes immediate destruction. To achieve smooth exit transitions, `LiveWindowManager` must maintain a `dyingWindows: [WindowID: DyingWindowState]` registry.
4. **Step 4 (Concurrent Retiling & Exit Animation)**: When `handleWindowDestroyed` is called:
   - The dying window is immediately removed from the layout tree (`engine.remove`, `niriEngine.removeWindow`), allowing remaining windows to immediately solve and animate into the freed space.
   - Concurrently, the dying window enters `dyingWindows`, its exit physics geometry is calculated via `WindowAnimationGeometry.makeExit`, and registered with `physicsEngine.animateWindow`.
5. **Step 5 (DisplayLink Compositing)**: From Observation 3, `CompositorAnimationLoop` steps `physicsEngine.step(dt:)` every 120Hz VBlank frame. Because `CompositorAnimationLoop` commits transforms and alphas for all active windows returned by `physicsEngine`, the dying window smoothly shrinks/slides and fades without requiring special compositor branching.
6. **Step 6 (Atomic Order Out on Settle)**: From Observation 3 and 4, when the dying window's physics oscillator settles, `physicsEngine.onSettle(wid:)` fires `handleDyingWindowSettled(wid:)`, which commits an atomic `SLSTransaction` calling `txn.order(wid: wid, mode: .out)` (`s_fn_SLSTransactionOrderWindow`) and `clearLockedBounds`, then purges `wid` from `dyingWindows`.
7. **Step 7 (Robustness & Invariants)**: If a dying window is re-created before settling, `handleWindowCreated` cancels the exit animation, removes it from `dyingWindows`, and restores normal management. If animations are disabled, the window orders out immediately.

---

## 3. Caveats

1. **Single-Monitor vs Multi-Monitor Slide Out**: In multi-monitor configurations where two displays are adjacent, a window sliding out towards an adjacent monitor will slide into the gap/boundary. `WindowAnimationGeometry.edgeOffsetRect` uses the window's current display tiling area (`displayTilingAreas[displayID]`), ensuring it clears the current monitor. For `.slideFade`, the alpha fade (1.0 $\to$ 0.0) guarantees it does not visibly intrude on adjacent screens.
2. **WindowServer Window Level Ordering**: Dying windows remain at their standard tiled window level during exit. If a special workspace or floating window is above them, the dying window stays underneath as expected.
3. **No Caveats on Concurrency**: All structs are strictly `Sendable`, and all state transitions are guarded by `LiveWindowManager.lock` (`NSRecursiveLock`) with callbacks fired outside locks.

---

## 4. Conclusion

The dynamic animation styles and exit physics pipeline design is fully specified, verified against Hyprland's reference implementation, and aligned with OmniBlack's Swift 6 architecture:
1. `Sources/OmniCore/AnimationStyle.swift` provides `SlideDirection`, `AnimationStyle`, and `WindowAnimationGeometry` (`makeEntrance` and `makeExit`).
2. `Sources/OmniCore/LiveWindowManager.swift` is enhanced with `dyingWindows`, `DyingWindowState`, `defaultAnimationStyle`, and the 2-phase unmapping pipeline (immediate layout retiling + concurrent exit physics + atomic `SLSTransactionOrderWindow(..., .out)` on settle).
3. The implementation requires zero public AX mutations, zero stubs, and operates completely within atomic `SLSTransaction` batches.

---

## 5. Verification Method

### 5.1 Compilation Verification
```bash
swift build
swift build -c release
```
Must compile with 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).

### 5.2 Test Execution
```bash
swift test --filter AnimationStyleTests
swift test --filter ExitPhysicsPipelineTests
swift test
```

### 5.3 Key Invariants to Validate
1. **Closest Edge Detection**: Given monitor `(0, 0, 1920, 1080)`:
   - Window at `(100, 400, 200, 200)` $\to$ midpoint `(200, 500)`. Distances: Left=200, Right=1720, Top=500, Bottom=580 $\implies$ `.left`.
   - Window at `(1600, 400, 200, 200)` $\to$ midpoint `(1700, 500)`. Distances: Left=1700, Right=220, Top=500, Bottom=580 $\implies$ `.right`.
   - Window at `(800, 50, 200, 100)` $\to$ midpoint `(900, 100)`. Distances: Left=900, Right=1020, Top=100, Bottom=980 $\implies$ `.top`.
   - Window at `(800, 900, 200, 100)` $\to$ midpoint `(900, 950)`. Distances: Left=900, Right=1020, Top=950, Bottom=130 $\implies$ `.bottom`.
2. **Dying Window Pipeline**:
   - When `handleWindowDestroyed(wid: 10)` is invoked with animated=true, `isDying(10)` returns `true` and `isTracked(10)` returns `false`.
   - Step physics forward until settled $\implies$ settle callback fires, `SLSTransactionOrderWindow(10, .out)` is committed, and `isDying(10)` returns `false`.
3. **Zero Stub Invariant**: All production code contains concrete implementations; no dummy returns.
