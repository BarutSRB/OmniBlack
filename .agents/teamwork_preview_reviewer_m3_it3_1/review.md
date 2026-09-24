# Milestone M3 Iteration 3: Code Correctness, Interface & Quality Review

**Reviewer**: `teamwork_preview_reviewer_m3_it3_1`  
**Roles**: Reviewer, Critic  
**Date**: 2026-09-22T05:06:00Z  
**Target Milestone**: Milestone M3 (Hyprland Dynamic Animations, Special Workspaces & Window Rules V2)  
**Status**: Complete  

---

## 1. Executive Summary & Verdict

**Verdict**: **APPROVE**  
**Integrity Audit**: **CLEAN (Zero Violations)**  
- No hardcoded test values, magic return fixtures, or bypasses embedded in production sources.
- No dummy or facade implementations; all production code in `Sources/OmniCore` implements real, thread-safe, mathematically grounded logic.
- Zero public AXUIElement mutations in production paths (strictly restricted/private SPIs and WindowServer transactions via `SLSTransaction`).
- 100% compliance with Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) with 0 warnings and 0 errors across debug and release builds.
- 100% test pass rate across the full repository test suite (80 suites, 782 tests passing cleanly).

---

## 2. Detailed Technical Review by Requirement

### 2.1 Special Workspace Autoclose, Backdrop Lifecycle & Focus Restoration (`LiveWindowManager.swift`)
- **Location**: `LiveWindowManager.swift:1078-1095` (`handleWindowDestroyed(wid:workspaceID:animated:)`)
- **Autoclose Logic**:
  When a window is destroyed, `specialWorkspaceManager.removeWindow(wid)` is called. In `SpecialWorkspaceManager.swift:202-217`, if the remaining window set for that special workspace becomes empty (`set.isEmpty`), `shouldClose` is returned as `true` and the workspace is removed from `activeSpecialOnDisplay`.
  `LiveWindowManager` evaluates `specialInfo.shouldClose`:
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
- **Analysis**:
  1. Previously, `handleWindowDestroyed` called `toggleSpecialWorkspace`, which inverted the state machine into Case 3 (reopening `"special:scratch"`) because `removeWindow` had already purged `activeSpecialOnDisplay`.
  2. The updated logic directly handles the autoclose event without re-triggering `toggleSpecialWorkspace`.
  3. `closeBackdrop(displayID: did)` orders out the Level 2 backdrop panel (`panel.orderOut(nil)`).
  4. The previous normal window is queried, focused via `handleWindowFocused(wid: prevNormal)`, and cleared from `previousFocusedNormalWindow`.
  5. `handleWindowFocused` guards against destroyed windows (`guard let window = trackedWindows[wid] else { return }`), and `SpecialWorkspaceManager.removeWindow` clears any matching `previousFocusedNormalWindow` entries.

### 2.2 Backdrop Panel Frame Updates & Display Disconnection (`LiveWindowManager.swift` & `SpecialWorkspaceManager.swift`)
- **Locations**:
  - `LiveWindowManager.swift:482-512` (`updateBackdropPanelGeometry`, `cleanupDisconnectedBackdrops`, `syncBackdropPanelGeometry`)
  - `LiveWindowManager.swift:600-641` (`refreshDisplayGeometries`)
  - `LiveWindowManager.swift:683-690` (`setDisplayTilingArea`)
  - `SpecialWorkspaceManager.swift:169-174` (`handleDisplayDisconnected`)
- **Analysis**:
  1. In `setDisplayTilingArea(_:for:)` and `refreshDisplayGeometries()`, `syncBackdropPanelGeometry(displayID:bounds:)` is dispatched. If executed on the main thread, `MainActor.assumeIsolated` applies the geometry immediately (`panel.setFrame(bounds, display: true)`). When invoked off-main, a `@MainActor Task` handles it asynchronously.
  2. In `refreshDisplayGeometries()`, `activeDisplays` is tracked against the system display list. For any display no longer present:
     - `specialWorkspaceManager.handleDisplayDisconnected(did)` removes active special workspace mappings and stale focus pointers under lock.
     - `cleanupDisconnectedBackdrops(activeDisplays:)` on `@MainActor` orders out and removes the orphaned `SpecialWorkspaceBackdropPanel` instances.
  3. Verified by `testScreenParametersChangedUpdatesBackdropPanelFrame` and `testRapidMultiDisplayMigrationChurn`.

### 2.3 Rapid Scratchpad Re-entrancy Logic & Physics Settle Protection (`LiveWindowManager.swift` & `PhysicsEngine.swift`)
- **Locations**:
  - `LiveWindowManager.swift:2356-2403` (`toggleSpecialWorkspace` - `case .open`)
  - `LiveWindowManager.swift:2405-2467` (`toggleSpecialWorkspace` - `case .close`)
  - `PhysicsEngine.swift:208-213` (`animateWindow`)
  - `PhysicsEngine.swift:295-322` (`cancelAnimation`)
  - `PhysicsEngine.swift:358-389` (`step(dt:)`)
- **Analysis**:
  1. **Multi-layer Settle Cancellation**:
     - When `toggleSpecialWorkspace` enters `case .open`, it calls `physics.cancelAnimation(wid: wid)` for each window ID, which immediately purges `settleHandlers.removeValue(forKey: wid)`.
     - When `animateWindow` is called, it also executes `settleHandlers.removeValue(forKey: wid)` under lock, preventing stale `.close` settle handlers from persisting into the entrance animation.
  2. **Double-Defense Guard in Settle Callback**:
     - In `case .close`, inside `physics.onSettle(wid:)`:
       ```swift
       if let special = self.specialWorkspaceManager.isWindowInSpecialWorkspace(settledWID) {
           if self.specialWorkspaceManager.displayHostingSpecial(special) != nil {
               // Special workspace has been reopened: maintain visibility
               return
           }
       } else {
           // Window unassigned or moved from special workspace: abort order-out
           return
       }
       ```
       If a rapid reopen occurs before the exit spring settles, `displayHostingSpecial(special)` returns non-nil, aborting the order-out transaction (`order(wid: mode: .out)` and `setAlpha(0.0)`).
  3. **Resting Bounds Integrity**:
     - In `case .open`, target geometry is resolved via `physicalBounds(for: wid) ?? currentVisualRect(for: wid) ?? ...`. Because `physicalBounds` stores the window's true uncompressed resting geometry, reopening a window mid-exit targets the true destination rect rather than an in-flight compressed rect.
  4. **Lock Order & Deadlock Prevention**:
     - In `PhysicsEngine.step(dt:)`, settled window records and their handlers are collected under lock. `lock.unlock()` is called *prior* to executing `globalSettle` and `handler(wid)`. This prevents deadlock when settle callbacks invoke physics operations.

---

## 3. Build & Concurrency Verification

| Verification Target | Command | Result | Warnings | Errors |
|---|---|---|---|---|
| Debug Build | `swift build` | Exited 0 | 0 | 0 |
| Release Build | `swift build -c release` | Exited 0 | 0 | 0 |
| Strict Concurrency | `.swiftLanguageMode(.v6)`, `-strict-concurrency=complete` | Pass | 0 | 0 |

---

## 4. Test Verification Matrix

| Test Suite | Tests Executed | Passed | Failed | Duration |
|---|---|---|---|---|
| `Milestone3BackdropAndLifecycleChallengerTests` | 8 | 8 | 0 | 2.65s |
| `SpecialWorkspaceManagerTests` | 10 | 10 | 0 | 0.07s |
| `Milestone3AnimationChallengerTests` | 9 | 9 | 0 | 1.38s |
| `Milestone3RulesAndScratchpadChallengerTests` | 18 | 18 | 0 | 1.78s |
| `Milestone3ChallengerStressTests` | 8 | 8 | 0 | 0.05s |
| **Full Repository Test Suite** (`swift test --no-parallel`) | **782** | **782** | **0** | **29.17s** |

---

## 5. Adversarial Review & Failure Mode Stress-Testing

### Challenge 1: Re-entrant Destruction during Exit Physics
- **Attack Scenario**: A window is undergoing exit animation; while in `dyingWindows`, another event triggers destruction of additional windows or re-enters `handleWindowDestroyed`.
- **Finding**: Tested in `testReentrantDestructionDuringSettleHook` (5 windows cascading). `NSRecursiveLock` handles re-entrancy cleanly; `dyingWindows` tracks each window independently; all 5 springs settled without leaking state or crashing.
- **Result**: PASS.

### Challenge 2: Rapid Re-Open Churn (100 Cycles)
- **Attack Scenario**: Alternating open/close commands every few milliseconds without waiting for springs to settle.
- **Finding**: Tested in `testRapidBackdropOpenClose100Cycles` and `testRapidScratchpadCloseAndReopenBeforeEquilibrium`. Backdrop panel level 2 invariant and visibility invariant held 100% of the time. No ghost order-outs occurred.
- **Result**: PASS.

### Challenge 3: Multi-Monitor Migration Churn Under Screen Changes
- **Attack Scenario**: Scratchpad migrated between 2 displays of differing aspect ratios (1920x1080 vs 2560x1440) 50 times in rapid succession.
- **Finding**: Tested in `testRapidMultiDisplayMigrationChurn`. Frame coordinates and Level 2 window stacking updated accurately on every migration without coordinate drift.
- **Result**: PASS.

---

## 6. Review Findings Summary

- **Critical Findings**: None.
- **Major Findings**: None.
- **Minor Findings / Recommendations**:
  - `syncBackdropPanelGeometry` uses `if Thread.isMainThread { MainActor.assumeIsolated { ... } } else { Task { @MainActor in ... } }`. This pattern is optimal for mixed test/production environments where tests run synchronously on `@MainActor` while daemon events may originate on background queues.

---

## 7. Conclusion

Milestone M3 Iteration 3 remediation is **fully verified, mathematically robust, thread-safe, and ready for integration**. Verdict: **APPROVE**.
