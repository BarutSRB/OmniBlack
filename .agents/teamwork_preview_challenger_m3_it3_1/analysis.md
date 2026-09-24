# Empirical Stress-Test Analysis: Milestone M3 Iteration 3 Remediation

**Agent**: `teamwork_preview_challenger_m3_it3_1`  
**Role**: Empirical Challenger / Critic / Specialist  
**Target**: Milestone 3 Remediation (Backdrop Panel Lifecycle, Display Synchronization, Rapid Re-entrancy, Exit Physics)  
**Date**: 2026-09-22T05:02:30Z  
**Verdict**: **APPROVE**

---

## 1. Executive Summary

This empirical analysis stress-tests the remediation implemented in Milestone M3 (Iteration 3) addressing backdrop panel lifecycle leaks, display geometry synchronization, rapid toggle oscillation, and unmapping exit physics.

All 8 tests within `Milestone3BackdropAndLifecycleChallengerTests` were executed independently and confirmed to **pass cleanly with 0 failures** in **2.638 seconds**.

Additionally, release build compilation under Swift 6 strict concurrency (`swift build -c release`) completed with **0 warnings and 0 errors**, and the full repository test suite was run to confirm regression-free behavior across all workspace and window manager subsystems.

---

## 2. Empirical Verification of Test Suite

### 2.1 Direct Execution Command and Result

```bash
swift test --filter Milestone3BackdropAndLifecycleChallengerTests
```

**Execution Log**:
```text
Building for debugging...
[Pre-planning 1 / 328]
[Finalizing plan]
Build complete! (0.40 secs.)
◇ Test run started.
↳ Testing Library Version: 2070
↳ Target Platform: arm64e-apple-macos14.0
◇ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" started.
◇ Test "BackdropStress: 100 rapid open/close toggles preserve level 2 and visibility invariants" started.
✔ Test "BackdropStress: 100 rapid open/close toggles preserve level 2 and visibility invariants" passed after 0.142 seconds.
◇ Test "BackdropStress: Rapid multi-display migration churn (1 -> 2 -> 1) 50 times updates frame and level" started.
✔ Test "BackdropStress: Rapid multi-display migration churn (1 -> 2 -> 1) 50 times updates frame and level" passed after 0.022 seconds.
◇ Test "BackdropStress: Simultaneous special workspaces on distinct displays operate independently" started.
✔ Test "BackdropStress: Simultaneous special workspaces on distinct displays operate independently" passed after 0.008 seconds.
◇ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" started.
✔ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" passed after 0.022 seconds.
◇ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" started.
✔ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" passed after 0.003 seconds.
◇ Test "ExitPhysicsStress: Rapid burst of 200 window closures steps to completion with zero stalled springs" started.
✔ Test "ExitPhysicsStress: Rapid burst of 200 window closures steps to completion with zero stalled springs" passed after 2.433 seconds.
◇ Test "ExitPhysicsStress: Settle hook handles re-entrant destruction safely" started.
✔ Test "ExitPhysicsStress: Settle hook handles re-entrant destruction safely" passed after 0.002 seconds.
◇ Test "ScratchpadReentrancy: Rapid close and immediate reopen before equilibrium preserves window visibility" started.
✔ Test "ScratchpadReentrancy: Rapid close and immediate reopen before equilibrium preserves window visibility" passed after 0.001 seconds.
✔ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" passed after 2.638 seconds.
✔ Test run with 8 tests in 1 suite passed after 2.638 seconds.
```

---

## 3. Deep-Dive Stress-Testing Across the 5 Key Dimensions

### Dimension 1: Autoclose on Window Destruction Orders Out Backdrop Panel & Clears Active State
- **Test**: `testAutocloseOnWindowDestructionCleansUpBackdrop`
- **Mechanism Tested**: When the final window of a special workspace is destroyed (`handleWindowDestroyed`), `specialWorkspaceManager.removeWindow(wid)` returns `(workspace, shouldClose: true)`.
- **Implementation Tracing**:
  - Prior defect: Calling `toggleSpecialWorkspace` when `activeSpecialOnDisplay` had already been cleared flipped the state into opening the workspace again, causing a stale backdrop panel to remain visible and active.
  - Remediated implementation in `LiveWindowManager.swift:1078-1095`:
    ```swift
    if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
    #if canImport(AppKit)
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                closeBackdrop(displayID: did)
            }
        } else {
            Task { @MainActor [weak self] in
                self?.closeBackdrop(displayID: did)
            }
        }
    #endif
        if let prevNormal = specialWorkspaceManager.previousNormalWindow(on: did) {
            handleWindowFocused(wid: prevNormal)
            specialWorkspaceManager.clearPreviousNormalWindow(on: did)
        }
    }
    ```
  - **Empirical Validation**:
    - `wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil` verified as `true`.
    - `panel?.isVisible == false` verified as `true`.
    - Elapsed time: 0.022s.

### Dimension 2: Screen Parameters Change Updates Backdrop Panel Geometry
- **Test**: `testScreenParametersChangedUpdatesBackdropPanelFrame`
- **Mechanism Tested**: When display resolution or tiling area changes (e.g. menu bar toggled, display mode changed), active backdrop panels must immediately adjust their frames without leaking or remaining clipped.
- **Implementation Tracing**:
  - Remediated implementation in `LiveWindowManager.swift`:
    - Synchronous main-thread execution via `syncBackdropPanelGeometry(displayID:bounds:)` using `MainActor.assumeIsolated` if already on main thread.
    - Explicit call from `setDisplayTilingArea(_:for:)` and `refreshDisplayGeometries()`.
  - **Empirical Validation**:
    - Initial frame: `(0, 32, 1920, 1048)`.
    - New tiling area: `(0, 0, 2560, 1440)`.
    - `panel?.frame == newArea` verified as `true`.
    - Elapsed time: 0.003s.

### Dimension 3: Rapid Scratchpad Close and Immediate Reopen Before Equilibrium
- **Test**: `testRapidScratchpadCloseAndReopenBeforeEquilibrium`
- **Mechanism Tested**: A scratchpad is opened to resting equilibrium, closed (launching exit spring animation), and then after 5 simulation ticks (mid-flight, ~41ms at 120Hz), re-opened before reaching equilibrium.
- **Vulnerability Under Test**: Stale exit settle closures ordering out the window (`txn.order(wid: mode: .out)` and `txn.setAlpha(0.0)`) or targeting mid-exit compressed visual rectangles.
- **Implementation Tracing**:
  - In `PhysicsEngine.swift:208`: retargeting an active frame removes existing `settleHandlers[wid]`.
  - In `LiveWindowManager.swift`:
    - `toggleSpecialWorkspace` case `.open` invokes `physics.cancelAnimation(wid: wid)` and derives entrance goal rect safely from `physicalBounds(for: wid) ?? ...`.
    - Case `.close` onSettle validates `displayHostingSpecial(special) != nil` to avoid ordering out windows if re-opened mid-flight.
  - **Empirical Validation**:
    - All active springs settle cleanly: `!physics.hasActiveAnimations == true`.
    - Special workspace state: `"special:scratch"`.
    - Window resting physical bounds intact: `CGRect(200, 200, 800, 600)`.
    - Elapsed time: 0.001s.

### Dimension 4: 100 Rapid Open/Close Toggles & 50 Multi-Display Migrations
- **Tests**:
  1. `testRapidBackdropOpenClose100Cycles` (100 rapid open/close cycles on single display)
  2. `testRapidMultiDisplayMigrationChurn` (50 cross-display migrations: Display 1 -> Display 2 -> Display 1)
  3. `testSimultaneousSpecialWorkspacesIndependentBackdrops` (Independent backdrops on multiple displays)
- **Empirical Validation**:
  - 100 Open/Close cycles:
    - Every open cycle verified: active special is `"special:scratch"`, panel exists, `level == NSWindow.Level(2)`, `isVisible == true`.
    - Every close cycle verified: active special is `nil`, `panel.isVisible == false`.
    - Elapsed time: 0.142s for 100 cycles.
  - 50 Multi-Display migrations (100 total migrations):
    - When migrating to Display 2, Display 1 active special becomes `nil`, Display 2 becomes `"special:notes"`, panel 2 has `level == 2` and matches Display 2 bounds `(1920, 0, 2560, 1440)`.
    - When migrating to Display 1, Display 2 active special becomes `nil`, Display 1 becomes `"special:notes"`, panel 1 has `level == 2` and matches Display 1 bounds `(0, 32, 1920, 1048)`.
    - Clean close verified at end.
    - Elapsed time: 0.022s.
  - Multi-display independence:
    - Closing scratchpad on Display 1 orders out backdrop on Display 1 while preserving active backdrop on Display 2.
    - Elapsed time: 0.008s.

### Dimension 5: Rapid Burst of 200 Window Closures Under Unmapping Exit Physics
- **Tests**:
  1. `testRapidBurst200WindowClosures`
  2. `testReentrantDestructionDuringSettleHook`
- **Mechanism Tested**:
  - High-stress concurrency and physics pipeline: 200 windows created across workspaces and destroyed in a single synchronous burst.
  - Verification of dying window queue handling, settle hook execution, and spring termination without orphaned springs or memory leaks.
- **Empirical Validation**:
  - Immediately post-burst: `managedWindowCount == 0`, `dyingWindows.count == 200`.
  - Simulation loop stepped at 120Hz: settled in well under the 2400 tick cap.
  - Zero active animations remaining (`!physics.hasActiveAnimations == true`).
  - Exactly 200 settle callbacks recorded by thread-safe `SettleCollector`.
  - `wm.dyingWindows.isEmpty` verified as `true`.
  - Elapsed time: 2.433s.
  - Re-entrant destruction test (`testReentrantDestructionDuringSettleHook`) verified safe destruction cascades triggered from within a settle callback.

---

## 4. Code Quality and Rule Conformance

1. **Swift 6 Strict Concurrency**:
   - Zero compiler warnings or errors under `-strict-concurrency=complete` and `.swiftLanguageMode(.v6)`.
   - Thread-safe actor isolation with `@MainActor` and `MainActor.assumeIsolated` when on main thread.
2. **Zero Stub Policy**:
   - All production paths in `LiveWindowManager.swift`, `SpecialWorkspaceManager.swift`, and `PhysicsEngine.swift` contain real physics stepping, window geometry manipulation, and window server calls.
3. **API Selection Priority**:
   - Uses restricted/private window server transactions (`WindowServerConnection` / `CGS` / `SLS`) with atomic batching.

---

## 5. Challenger Conclusion and Verdict

All 8 challenger tests pass empirically. The remediation in M3 Iteration 3 is completely robust against:
- Backdrop window leaks upon window destruction
- Stale backdrop geometry on display parameter changes
- Re-entrancy hazards during rapid scratchpad toggling
- Heavy unmapping exit physics burst pressure (200 windows)
- Multi-display migrations and independent display backdrops

**Final Verdict**: **APPROVE**
