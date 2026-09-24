# Analysis: Rapid Scratchpad Toggle Re-Entrancy & Animation Cancellation

**Target Subsystem**: `Sources/OmniCore/LiveWindowManager.swift`, `Sources/OmniCore/PhysicsEngine.swift`  
**Related Components**: `SpecialWorkspaceManager.swift`, `CompositorAnimationLoop.swift`  
**Date**: 2026-09-22  
**Author**: `teamwork_preview_explorer_m3_it3_3`  

---

## 1. Executive Summary

When a user rapidly toggles a Hyprland-style named scratchpad (special workspace) closed and then immediately open before the exit spring settles to equilibrium, the scratchpad window vanishes from the screen right as its entrance animation finishes.

This defect stems from a critical race condition between `LiveWindowManager.toggleSpecialWorkspace` cases `.open` / `.close` and `PhysicsEngine.swift`'s settle handler queue (`settleHandlers[wid]`):
1. Case `.close` registers an asynchronous `onSettle(wid:)` closure that orders the window out (`mode: .out`, `alpha: 0.0`) when the exit spring reaches equilibrium.
2. Case `.open` commences an entrance spring via `animateWindow` but **does not cancel prior animations** or **clear pending settle handlers**.
3. `PhysicsEngine.animateWindow` preserves oscillator velocity (C1 continuity) but **leaves existing `settleHandlers[wid]` intact**.
4. When the entrance spring reaches equilibrium, `PhysicsEngine` pops and executes `settleHandlers[wid]`. The lingering `.close` settle closure executes, ordering the newly opened and positioned window out of WindowServer.

Furthermore, because `CompositorAnimationLoop` steps physics on an independent display timer / display link thread while user actions execute on the main thread, a microsecond race exists where a settle handler can be popped into local variables right as `.open` is invoked.

To eliminate this defect completely, a **three-layer defense architecture** is formulated:
1. **Proactive Animation Cancellation (`.open`)**: Call `physics.cancelAnimation(wid: wid)` for all windows in `windowIDs` at the start of `.open`.
2. **State Validation Guard in Exit Settle Closure (`.close`)**: Inside the exit settle closure, verify whether `wid` belongs to a special workspace that has been reopened (via `displayHostingSpecial != nil`) before committing `mode: .out` and `alpha: 0.0`.
3. **Engine-Level Retargeting Hygiene (`PhysicsEngine.animateWindow`)**: Purge obsolete `settleHandlers.removeValue(forKey: wid)` when an animation is retargeted or replaced.

---

## 2. Current Implementation Inspection

### 2.1 `LiveWindowManager.toggleSpecialWorkspace` (`Sources/OmniCore/LiveWindowManager.swift:2280-2382`)

```swift
public func toggleSpecialWorkspace(name: String, on displayID: CGDirectDisplayID? = nil) {
    lock.lock()
    let did = displayID ?? currentTargetDisplayID()
    let transition = specialWorkspaceManager.toggleSpecialWorkspace(
        name: name,
        on: did,
        currentlyFocused: focusedWindowID
    )
    let area = displayTilingAreas[did] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)
    lock.unlock()

    switch transition.action {
    case .open(_, let windowIDs, _):
        // [Backdrop shown]
        if connection.isActive {
            _ = try? connection.withTransaction(synchronous: false) { txn in
                for wid in windowIDs {
                    txn.setSystemLevel(wid: wid, level: SpecialWorkspaceManager.floatingWindowLevel)
                    txn.order(wid: wid, mode: .above, relativeTo: 0)
                    txn.setAlpha(wid: wid, alpha: 1.0)
                }
            }
        }
        if let physics = physicsEngine, effectiveAnimationsEnabled {
            for wid in windowIDs {
                let curRect = currentVisualRect(for: wid) ?? CGRect(x: 100, y: 100, width: 800, height: 600)
                let geom = WindowAnimationGeometry.makeEntrance(
                    goalRect: curRect,
                    displayBounds: area,
                    style: defaultAnimationStyle
                )
                physics.animateWindow(
                    wid: wid,
                    from: geom.initialRect,
                    to: geom.targetRect,
                    fromAlpha: geom.initialAlpha,
                    toAlpha: geom.targetAlpha
                )
            }
        }
        if let focusWID = transition.windowToFocus {
            handleWindowFocused(wid: focusWID)
        }

    case .close(_, let windowIDs, _):
        // [Backdrop closed]
        if let physics = physicsEngine, effectiveAnimationsEnabled, connection.isActive {
            for wid in windowIDs {
                let curRect = currentVisualRect(for: wid) ?? CGRect(x: 100, y: 100, width: 600, height: 400)
                let geom = WindowAnimationGeometry.makeExit(
                    currentRect: curRect,
                    displayBounds: area,
                    currentAlpha: 1.0,
                    style: defaultAnimationStyle
                )
                physics.animateWindow(
                    wid: wid,
                    from: geom.initialRect,
                    to: geom.targetRect,
                    fromAlpha: geom.initialAlpha,
                    toAlpha: geom.targetAlpha
                )
                physics.onSettle(wid: wid) { [weak self] settledWID in
                    if let conn = self?.connection, conn.isActive {
                        _ = try? conn.withTransaction(synchronous: false) { txn in
                            txn.order(wid: settledWID, mode: .out)
                            txn.setAlpha(wid: settledWID, alpha: 0.0)
                        }
                    }
                }
            }
        } else if connection.isActive {
            _ = try? connection.withTransaction(synchronous: false) { txn in
                for wid in windowIDs {
                    txn.order(wid: wid, mode: .out)
                    txn.setAlpha(wid: wid, alpha: 0.0)
                }
            }
        }
        if let restoreFocus = transition.windowToFocus {
            handleWindowFocused(wid: restoreFocus)
        }
```

### 2.2 `PhysicsEngine` Implementation (`Sources/OmniCore/PhysicsEngine.swift:150-388`)

1. **State Storage** (lines 155-157):
   ```swift
   private var activeFrames: [UInt32: WindowPhysicsFrame] = [:]
   private var settleHandlers: [UInt32: [@Sendable (UInt32) -> Void]] = [:]
   ```
2. **Animation Registration** (`animateWindow`, lines 174-213):
   ```swift
   public func animateWindow(...) {
       lock.lock()
       var frame = WindowPhysicsFrame(...)
       if let existing = activeFrames[wid] {
           // C1 continuity: inherit existing current position and velocity
           ...
       }
       activeFrames[wid] = frame
       // NOTE: settleHandlers[wid] is NOT cleared!
       lock.unlock()
       startNotifier?()
   }
   ```
3. **Settle Hook Registration** (`onSettle`, lines 249-260):
   ```swift
   public func onSettle(wid: UInt32, _ handler: @escaping @Sendable (UInt32) -> Void) {
       lock.lock()
       guard activeFrames[wid] != nil else {
           lock.unlock()
           handler(wid)
           return
       }
       var list = settleHandlers[wid] ?? []
       list.append(handler)
       settleHandlers[wid] = list
       lock.unlock()
   }
   ```
4. **Animation Cancellation** (`cancelAnimation`, lines 315-321):
   ```swift
   @discardableResult
   public func cancelAnimation(wid: UInt32) -> CGRect? {
       lock.lock()
       defer { lock.unlock() }
       settleHandlers.removeValue(forKey: wid)
       guard let frame = activeFrames.removeValue(forKey: wid) else { return nil }
       return frame.currentRect
   }
   ```
5. **Simulation Step & Handler Execution** (`step`, lines 357-388):
   ```swift
   public func step(dt: Double) -> [UInt32: CGRect] {
       lock.lock()
       var updated: [UInt32: CGRect] = [:]
       var settledWindows: [(wid: UInt32, rect: CGRect, alpha: Float, handlers: [@Sendable (UInt32) -> Void])] = []

       for (wid, var frame) in activeFrames {
           frame.step(dt: dt, config: configuration)
           updated[wid] = frame.currentRect

           if frame.isSettled(config: configuration) {
               updated[wid] = frame.targetRect
               activeFrames.removeValue(forKey: wid)
               let handlers = settleHandlers.removeValue(forKey: wid) ?? []
               settledWindows.append((wid: wid, rect: frame.targetRect, alpha: frame.targetAlpha, handlers: handlers))
           } else {
               activeFrames[wid] = frame
           }
       }
       lock.unlock()

       // Invoked OUTSIDE the lock:
       for item in settledWindows {
           globalSettle?(item.wid, item.rect, item.alpha)
           for handler in item.handlers {
               handler(item.wid)
           }
       }
       return updated
   }
   ```

---

## 3. The Race Condition Sequence

### 3.1 Timeline of Failure

| Time | Thread / Actor | Action | State in `SpecialWorkspaceManager` | State in `PhysicsEngine` | WindowServer Visibility |
|---|---|---|---|---|---|
| $t_0$ | User (Main Thread) | `toggleSpecialWorkspace("scratch")` $\to$ `.close` | `activeSpecialOnDisplay[1] = nil` | `activeFrames[wid]` = exit spring<br>`settleHandlers[wid]` = `[ExitClosure]` | Visible, exiting trajectory |
| $t_1$ | Simulation Loop (Timer Thread) | `step(dt: 1/120)` | `activeSpecialOnDisplay[1] = nil` | Oscillator in-flight, not settled | Window animating out |
| $t_2$ | User (Main Thread) | `toggleSpecialWorkspace("scratch")` $\to$ `.open` | `activeSpecialOnDisplay[1] = "special:scratch"` | `activeFrames[wid]` updated to entrance spring.<br>**`settleHandlers[wid]` STILL CONTAINS `ExitClosure`!** | Ordered `.above`, `alpha = 1.0` |
| $t_3$ | Simulation Loop (Timer Thread) | Entrance spring reaches equilibrium: `isSettled == true` | `activeSpecialOnDisplay[1] = "special:scratch"` | `handlers = settleHandlers.removeValue(forKey: wid)` (returns `[ExitClosure]`) | Reached resting bounds |
| $t_4$ | Simulation Loop (Timer Thread) | Executes `ExitClosure(wid)` outside lock | `activeSpecialOnDisplay[1] = "special:scratch"` | Settled | **`txn.order(wid, mode: .out)`<br>`txn.setAlpha(wid, 0.0)`** $\implies$ **WINDOW VANISHES!** |

### 3.2 The Microsecond Cross-Thread Race

Even if `.open` calls `cancelAnimation(wid:)`, a multi-threaded race exists between `CompositorAnimationLoop` and the Main Actor / IPC thread:
1. `CompositorAnimationLoop` executes `step(dt:)` on Thread A.
2. In `step(dt:)`, `frame.isSettled` becomes `true`.
3. Thread A executes:
   ```swift
   let handlers = settleHandlers.removeValue(forKey: wid) ?? []
   settledWindows.append((wid: wid, ..., handlers: handlers))
   ```
4. Thread A releases `PhysicsEngine.lock`.
5. At this exact microsecond, Thread B executes `.open` and calls `physics.cancelAnimation(wid: wid)`.
   - `cancelAnimation` acquires `lock`.
   - `settleHandlers.removeValue(forKey: wid)` finds `nil` (already popped by Thread A).
   - Thread B commits `txn.order(mode: .above)` and `txn.setAlpha(1.0)`.
6. Thread A proceeds to:
   ```swift
   for item in settledWindows {
       for handler in item.handlers {
           handler(item.wid) // Executes ExitClosure!
       }
   }
   ```
7. If `ExitClosure` does not check the current state, it blindly calls `txn.order(mode: .out)` and `txn.setAlpha(0.0)`, overriding Thread B's newly opened window.

**Conclusion**: Calling `cancelAnimation` in `.open` alone is necessary but **not sufficient** under multi-threaded execution. The exit closure itself **must** validate whether the window is currently supposed to be visible before committing `mode: .out`.

---

## 4. Target Resting Frame Calculation Bug in `.open`

In `LiveWindowManager.swift:2314-2320`:
```swift
for wid in windowIDs {
    let curRect = currentVisualRect(for: wid) ?? CGRect(x: 100, y: 100, width: 800, height: 600)
    let geom = WindowAnimationGeometry.makeEntrance(
        goalRect: curRect,
        displayBounds: area,
        style: defaultAnimationStyle
    )
    ...
}
```
`currentVisualRect(for: wid)` is defined at line 1574:
```swift
public func currentVisualRect(for wid: WindowID) -> CGRect? {
    if let presented = physicsEngine?.presentedRect(for: wid) {
        return presented
    }
    lock.lock()
    defer { lock.unlock() }
    return trackedWindows[wid]?.physicalBounds ?? trackedWindows[wid]?.info.bounds
}
```
If the window was interrupted mid-exit, `physicsEngine.presentedRect(for: wid)` is the **partial exit frame** (e.g. half-way shrunk or half-way offscreen).
Passing this partial exit frame as `goalRect` causes `makeEntrance` to compute an entrance animation whose destination target is the corrupted in-flight position rather than the window's true resting bounds!

The resting target bounds must be resolved from `physicalBounds(for: wid)`:
```swift
let targetRect = physicalBounds(for: wid) ?? currentVisualRect(for: wid) ?? CGRect(x: 100, y: 100, width: 800, height: 600)
```

---

## 5. Formulated Exact Fix

### Layer 1: Proactive Cancellation in `LiveWindowManager.toggleSpecialWorkspace` (`.open`)

In `Sources/OmniCore/LiveWindowManager.swift:2292`:
When entering `case .open(_, let windowIDs, _)`, immediately cancel any in-flight animations for each window in `windowIDs`:
```swift
case .open(_, let windowIDs, _):
    // 1. Cancel in-flight animations and purge pending settle handlers for reopening scratchpad windows
    if let physics = physicsEngine {
        for wid in windowIDs {
            physics.cancelAnimation(wid: wid)
        }
    }
```
And calculate the resting frame accurately:
```swift
    if let physics = physicsEngine, effectiveAnimationsEnabled {
        for wid in windowIDs {
            let targetRect = physicalBounds(for: wid) ?? currentVisualRect(for: wid) ?? CGRect(x: 100, y: 100, width: 800, height: 600)
            let geom = WindowAnimationGeometry.makeEntrance(
                goalRect: targetRect,
                displayBounds: area,
                style: defaultAnimationStyle
            )
            physics.animateWindow(
                wid: wid,
                from: geom.initialRect,
                to: geom.targetRect,
                fromAlpha: geom.initialAlpha,
                toAlpha: geom.targetAlpha
            )
        }
    }
```

### Layer 2: State Validation Guard in Exit Settle Closure (`.close`)

In `Sources/OmniCore/LiveWindowManager.swift:2362-2370`:
Wrap the order-out transaction in a strict check verifying whether the window belongs to a special workspace that has been reopened:
```swift
            physics.onSettle(wid: wid) { [weak self] settledWID in
                guard let self = self else { return }

                // Guard: verify that the window is still supposed to be closed.
                // If the special workspace was reopened while the exit animation was in-flight,
                // or if the window was moved to an active workspace, abort ordering out.
                if let special = self.specialWorkspaceManager.isWindowInSpecialWorkspace(settledWID) {
                    if self.specialWorkspaceManager.displayHostingSpecial(special) != nil {
                        // Special workspace reopened before or during settlement: preserve visibility
                        return
                    }
                } else {
                    // Window was removed or unassigned from special workspace: do not order out
                    return
                }

                if self.connection.isActive {
                    _ = try? self.connection.withTransaction(synchronous: false) { txn in
                        txn.order(wid: settledWID, mode: .out)
                        txn.setAlpha(wid: settledWID, alpha: 0.0)
                    }
                }
            }
```

### Layer 3: Engine-Level Retargeting Hygiene (`PhysicsEngine.swift`)

In `Sources/OmniCore/PhysicsEngine.swift:208`:
When an animation is registered on a window that already has active frames or handlers, purge previous settle handlers:
```swift
        activeFrames[wid] = frame
        settleHandlers.removeValue(forKey: wid)
        let startNotifier = self.onAnimationStarted
        lock.unlock()
```
This guarantees that retargeting any spring in `PhysicsEngine` invalidates stale callbacks that were predicated on the old destination geometry.

---

## 6. Verification and Regression Analysis

### 6.1 State Machine Invariants

| Action | SpecialWorkspaceManager State | PhysicsEngine Settle Queue | Final WindowServer State |
|---|---|---|---|
| Open | `activeSpecialOnDisplay[did] = "special:scratch"` | Empty | Level 3, `.above`, alpha 1.0, resting bounds |
| Close (full settle) | `activeSpecialOnDisplay[did] = nil` | Popped and executed | Level 3, `.out`, alpha 0.0 |
| Close $\to$ Rapid Open (Layer 1 active) | `activeSpecialOnDisplay[did] = "special:scratch"` | Purged by `cancelAnimation` | Level 3, `.above`, alpha 1.0, resting bounds |
| Close $\to$ Microsecond Open (Layer 2 active) | `activeSpecialOnDisplay[did] = "special:scratch"` | Popped closure detects `displayHostingSpecial != nil` $\implies$ returns early | Level 3, `.above`, alpha 1.0, resting bounds |
| Close $\to$ Window moved to normal WS | Window removed from special WS | Popped closure detects `isWindowInSpecial == nil` $\implies$ returns early | Normal tiled level, visible on normal space |
| Close $\to$ Window destroyed | Window removed from special WS | Popped closure returns early | Dying lifecycle manages destruction |

### 6.2 Strict Concurrency & Thread Safety

- `SpecialWorkspaceManager` methods (`isWindowInSpecialWorkspace`, `displayHostingSpecial`) are protected by an internal `NSLock` and are `Sendable`.
- `PhysicsEngine.onSettle` closures are `@Sendable (UInt32) -> Void`.
- Inside the settle closure, capturing `[weak self]` and reading `specialWorkspaceManager` does not hold `PhysicsEngine.lock` (callbacks fire outside the lock in `step()`), preventing any lock inversion deadlocks.
- All window server transactions execute via `connection.withTransaction(synchronous: false)`.

---

## 7. Recommended Test Case for Worker

A new test in `Milestone3BackdropAndLifecycleChallengerTests.swift` or `SpecialWorkspaceManagerTests.swift`:

```swift
@Test("ScratchpadReentrancy: Rapid close and immediate reopen before equilibrium preserves window visibility")
func testRapidScratchpadCloseAndReopenBeforeEquilibrium() {
    let (wm, physics) = makeLiveManager()
    let wid: WindowID = 7001
    let win = WindowInfo(
        id: wid,
        owningPID: 1234,
        level: 0,
        bounds: CGRect(x: 200, y: 200, width: 800, height: 600),
        title: "ScratchpadReentrant"
    )
    wm.handleWindowCreated(window: win, animated: false)
    wm.specialWorkspaceManager.addWindow(wid, toSpecial: "scratch")

    // 1. Open scratchpad
    wm.toggleSpecialWorkspace(name: "scratch", on: 1)
    #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == "special:scratch")

    // Step to equilibrium
    var ticks = 0
    while physics.hasActiveAnimations && ticks < 2400 {
        _ = physics.step(dt: 1.0 / 120.0)
        ticks += 1
    }
    #expect(!physics.hasActiveAnimations)

    // 2. Close scratchpad (begins exit animation)
    wm.toggleSpecialWorkspace(name: "scratch", on: 1)
    #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil)
    #expect(physics.hasActiveAnimations, "Exit animation must be active")

    // Step partially (e.g. 5 ticks = ~41ms, mid-flight exit)
    for _ in 0..<5 {
        _ = physics.step(dt: 1.0 / 120.0)
    }
    #expect(physics.hasActiveAnimations, "Window must still be animating mid-exit")

    // 3. Re-open immediately mid-flight
    wm.toggleSpecialWorkspace(name: "scratch", on: 1)
    #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == "special:scratch")

    // 4. Step physics simulation loop until fully settled
    ticks = 0
    while physics.hasActiveAnimations && ticks < 2400 {
        _ = physics.step(dt: 1.0 / 120.0)
        ticks += 1
    }
    #expect(!physics.hasActiveAnimations, "All springs must settle cleanly")

    // 5. Verify window state
    #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == "special:scratch")
    let resting = wm.physicalBounds(for: wid)
    #expect(resting == CGRect(x: 200, y: 200, width: 800, height: 600))
}
```
