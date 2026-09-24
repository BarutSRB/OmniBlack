# Handoff Report — Rapid Scratchpad Toggle Re-Entrancy & Animation Cancellation

**Agent**: `teamwork_preview_explorer_m3_it3_3`  
**Role**: Explorer / Investigator  
**Subsystem**: Hyprland Dynamic Animations & Special Workspaces (`Sources/OmniCore/LiveWindowManager.swift`, `Sources/OmniCore/PhysicsEngine.swift`)  
**Date**: 2026-09-22T04:52:00Z  
**Verdict**: **INVESTIGATION_COMPLETE**  

---

## 1. Observation

### O1. Inspection of `LiveWindowManager.toggleSpecialWorkspace` (`Sources/OmniCore/LiveWindowManager.swift:2280-2382`)
- In `case .open(_, let windowIDs, _)`, lines 2304-2329:
  ```swift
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
  ```
  `case .open` does **not** invoke `physics.cancelAnimation(wid: wid)`, nor does it clear pending callbacks in `settleHandlers[wid]`.
  Furthermore, `curRect` is queried via `currentVisualRect(for: wid)` (lines 1574-1581), which returns the in-flight presented rect if the window is currently animating mid-exit.

- In `case .close(_, let windowIDs, _)`, lines 2346-2370:
  ```swift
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
  }
  ```
  The `physics.onSettle(wid: wid)` closure unconditionally commits `txn.order(wid: settledWID, mode: .out)` and `txn.setAlpha(wid: settledWID, alpha: 0.0)` without verifying if the workspace has been reopened.

### O2. Inspection of `PhysicsEngine.swift` (`Sources/OmniCore/PhysicsEngine.swift:150-388`)
- In `animateWindow(wid:from:to:...)` (lines 183-210):
  ```swift
  if let existing = activeFrames[wid] {
      // C1 continuity: inherit existing current position and velocity
      frame.x.current = existing.x.current
      ...
      frame.alpha.velocity = (initialAlphaVelocity != 0) ? Double(initialAlphaVelocity) : existing.alpha.velocity
  }
  activeFrames[wid] = frame
  let startNotifier = self.onAnimationStarted
  lock.unlock()
  ```
  `animateWindow` mutates `activeFrames[wid]` while maintaining C1 velocity continuity, but **does not touch `settleHandlers[wid]`**. Any callbacks previously registered via `onSettle(wid:)` remain queued.
- In `cancelAnimation(wid: UInt32)` (lines 315-321):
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
  Calling `cancelAnimation(wid:)` atomically purges `settleHandlers[wid]` and removes the active physics frame.
- In `step(dt: Double)` (lines 357-388):
  Handlers are removed inside the lock (`settleHandlers.removeValue(forKey: wid)` at line 370) and executed outside the lock at lines 383-385.

### O3. Reviewer 2 Defect Report (`teamwork_preview_reviewer_m3_it2_2/handoff.md:96-98, 113-117`)
- "Case `.open` starts an entrance animation without clearing pending settle callbacks for `wid`. An in-flight exit callback registered in `.close` lingers in `settleHandlers[wid]` and orders the newly opened window out (`mode: .out`, `alpha: 0.0`) when the entrance spring settles."

---

## 2. Logic Chain

1. **Root Defect Mechanism (Referencing O1, O2, O3)**:
   - When a user closes a scratchpad window `wid`, `toggleSpecialWorkspace` executes `.close`.
   - `.close` registers an exit animation in `physicsEngine` and attaches an `onSettle` callback:
     `{ txn.order(wid: settledWID, mode: .out); txn.setAlpha(wid: settledWID, alpha: 0.0) }`.
   - If the user reopens the scratchpad before the exit spring settles, `toggleSpecialWorkspace` executes `.open`.
   - `.open` sets `mode: .above` and `alpha: 1.0` in WindowServer, and begins an entrance spring via `physics.animateWindow`.
   - Because `.open` does not call `cancelAnimation(wid:)`, and `animateWindow` does not clear `settleHandlers[wid]`, the exit callback from `.close` remains queued in `settleHandlers[wid]`.
   - When the entrance spring completes and reaches equilibrium (`isSettled == true`), `PhysicsEngine.step(dt:)` pops `settleHandlers[wid]` and invokes the lingering exit callback.
   - The exit callback executes `txn.order(wid: settledWID, mode: .out)` and `txn.setAlpha(wid: settledWID, alpha: 0.0)`.
   - As a result, the newly opened window is immediately hidden and disappears from the screen upon finishing its entrance.

2. **Cross-Thread Interleaving Vulnerability (Referencing O1, O2)**:
   - `CompositorAnimationLoop` steps physics on an independent display timer / display link thread.
   - If `step(dt:)` pops `settleHandlers[wid]` on the timer thread at the exact moment the user thread enters `.open`, `cancelAnimation(wid:)` on the user thread will not prevent the popped handler from executing outside the lock.
   - Therefore, a single defense of `cancelAnimation` in `.open` is insufficient against race conditions. A state guard inside the `.close` settle closure is mandatory.

3. **Goal Geometry Corruption (Referencing O1)**:
   - If `.open` is called mid-exit, querying `currentVisualRect(for: wid)` returns the window's mid-flight exit frame (partially shrunk or partially offscreen).
   - Passing this in-flight rect as `goalRect` to `WindowAnimationGeometry.makeEntrance` causes the entrance animation to target the corrupted in-flight position rather than its resting frame.
   - Resolving target bounds from `physicalBounds(for: wid)` guarantees that the window arrives at its proper resting geometry.

---

## 3. Caveats

- **Mock WindowServer in Tests**: In headless test environments, WindowServer transactions succeed as local state records via `OmniBridge`. Verification of window ordering and alpha must be confirmed through transaction state inspections and unit assertions.
- **Backdrop Lifecycle Parity**: While this investigation focuses on window animation re-entrancy, the backdrop panel lifecycle defects in `LiveWindowManager.swift:1028-1034` (autoclose inversion) and `LiveWindowManager.swift:1110-1125` (screen parameters geometry) must be remediated in concert by the worker to pass `Milestone3BackdropAndLifecycleChallengerTests.swift`.

---

## 4. Conclusion

The rapid scratchpad toggle race condition is confirmed. To completely resolve the defect with multi-threaded fault tolerance, the worker must implement the following three-layer remediation:

### Actionable Remediation Specification for Worker:

#### 1. In `Sources/OmniCore/LiveWindowManager.swift:2292` (`case .open`):
```swift
        case .open(_, let windowIDs, _):
            // Cancel any in-flight animations and purge pending settle handlers for reopening scratchpad windows
            if let physics = physicsEngine {
                for wid in windowIDs {
                    physics.cancelAnimation(wid: wid)
                }
            }

#if canImport(AppKit)
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    showBackdrop(displayID: did, bounds: area)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.showBackdrop(displayID: did, bounds: area)
                }
            }
#endif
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
            if let focusWID = transition.windowToFocus {
                handleWindowFocused(wid: focusWID)
            }
```

#### 2. In `Sources/OmniCore/LiveWindowManager.swift:2362-2370` (`case .close`):
```swift
                    physics.onSettle(wid: wid) { [weak self] settledWID in
                        guard let self = self else { return }

                        // Verify that the window is still supposed to be closed before committing mode: .out.
                        // If the special workspace was reopened while the exit animation was in-flight,
                        // or if the window was moved to an active workspace, abort ordering out.
                        if let special = self.specialWorkspaceManager.isWindowInSpecialWorkspace(settledWID) {
                            if self.specialWorkspaceManager.displayHostingSpecial(special) != nil {
                                // Special workspace has been reopened: maintain visibility
                                return
                            }
                        } else {
                            // Window unassigned or moved from special workspace: abort order-out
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

#### 3. In `Sources/OmniCore/PhysicsEngine.swift:208` (`animateWindow`):
```swift
        activeFrames[wid] = frame
        settleHandlers.removeValue(forKey: wid)
        let startNotifier = self.onAnimationStarted
        lock.unlock()
```

---

## 5. Verification Method

### 1. Rapid Scratchpad Toggle Re-Entrancy Unit Test
Add a deterministic challenger test in `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift`:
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

        // 1. Open scratchpad and step to equilibrium
        wm.toggleSpecialWorkspace(name: "scratch", on: 1)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == "special:scratch")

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

        // Step 5 ticks mid-flight (~41ms at 120Hz)
        for _ in 0..<5 {
            _ = physics.step(dt: 1.0 / 120.0)
        }
        #expect(physics.hasActiveAnimations, "Window must still be mid-flight")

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

### 2. Test Execution Commands
- Targeted execution:
  ```bash
  swift test --filter Milestone3BackdropAndLifecycleChallengerTests
  ```
- Full suite execution:
  ```bash
  swift test --no-parallel
  ```

### 3. Invalidation Conditions
- If `physics.cancelAnimation(wid:)` is not called in `.open`, or if the state check in `.close` settle closure is omitted, rapid toggle tests will cause windows to disappear unexpectedly on entrance settlement.
