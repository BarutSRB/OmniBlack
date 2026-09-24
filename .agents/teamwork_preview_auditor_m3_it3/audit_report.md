# Forensic Integrity Audit Report — Milestone M3 Iteration 3

**Work Product**: Milestone M3 (Hyprland Dynamic Animations, Special Workspaces & Window Rules V2) — Iteration 3 Remediation  
**Auditor**: `teamwork_preview_auditor_m3_it3`  
**Profile**: General Project (Integrity Mode: `development` per `ORIGINAL_REQUEST.md`)  
**Timestamp**: 2026-09-22T05:07:00Z  
**Verdict**: **CLEAN**

---

## Executive Summary

A comprehensive, adversarial forensic integrity audit was conducted on Milestone M3 Iteration 3. The audit verified that all reported defects from Iteration 2 (specifically, backdrop panel lifecycle autoclose leak, display geometry synchronization on screen parameters change, and scratchpad rapid toggle re-entrancy settle races) have been genuinely remediated with zero regressions. The codebase demonstrates strict adherence to the AGENTS.md API Selection Hierarchy (Restricted > Private > Public), 100% zero public `AXUIElement` or `AppKit` mutations on managed client windows, atomic `SLSTransaction` batching, zero stubs/fakes in production code, and clean compilation and execution under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).

---

## Phase Results

| # | Check Description | Status | Evidence / Details |
|---|-------------------|:------:|---------------------|
| 1 | **Stub, Dummy & Mock Detection** | **PASS** | Exhaustive scanning across `Sources/OmniCore/` and `Sources/OmniBridge/` revealed zero TODOs, zero FIXMEs, zero fake implementations, and zero hardcoded test returns. Generic MIG stub in `OmniBridge.c` strictly applies to unhandled Apple Dock routines to avoid WindowServer aborts, while M3 routines are fully wired. `OMNIBLACK_MOCK_TOUCH` is an optional diagnostic/test environment switch that does not affect production touch paths. |
| 2 | **AGENTS.md API Selection Hierarchy Compliance** | **PASS** | 100% zero public `AXUIElement` or `AppKit` window mutations in production paths. Window movements, sizing, transforms, and space assignments strictly utilize private SkyLight CGS/SLS APIs (`SLSTransaction*`, `_SLSMoveWindow`, `_SLSMoveWindowWithGroup`). Focus and process fronting use private `_SLPSSetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)` and `OmniBridge_SetSpaceFrontPSN`. Public AX mutation spy (`OmniBridge_GetAXMutationCount()`) remained strictly 0 across all window operations. |
| 3 | **Atomic SLSTransaction Batching** | **PASS** | All WindowServer visual transform, geometry, level, alpha, and order modifications in `LiveWindowManager.swift`, `CompositorAnimationLoop.swift`, and `WindowTransaction.swift` are batched atomically within `withTransaction` blocks committing via `OmniBridge_TransactionCommit` (`SLSTransactionCommit`). Even the active hardware border window transform is batched in lockstep in the identical transaction with target client windows. |
| 4 | **SpecialWorkspaceBackdropPanel Utilization & Invariants** | **PASS** | `SpecialWorkspaceBackdropPanel` is an `NSPanel` subclass configured at Level 2 (`NSWindow.Level(2)` / `SpecialWorkspaceManager.backdropWindowLevel`), `dimAlpha = 0.4`, `.borderless, .nonactivatingPanel`, and `canBecomeKey = false`, `canBecomeMain = false` (guaranteeing zero key focus theft). Verified genuinely managed in `backdropPanels[displayID]`: properly ordered out upon window destruction autoclose in `handleWindowDestroyed(wid:)`, synchronized on resolution/tiling area changes via `syncBackdropPanelGeometry(displayID:bounds:)`, and cleaned up on monitor disconnection. |
| 5 | **Swift 6 Strict Concurrency Compilation & Test Suite** | **PASS** | Debug build (`swift build`): Exit Code 0, 0 warnings, 0 errors. Release build (`swift build -c release`): Exit Code 0, 0 warnings, 0 errors. Full test suite (`swift test --no-parallel`): Exit Code 0, 80 suites passed, 782 tests passed, 0 failures, 0 regressions. Challenger suite (`Milestone3BackdropAndLifecycleChallengerTests`): 8/8 tests passed in 2.626s. Milestone 3 suites (`swift test --filter Milestone3`): 43/43 tests passed in 2.779s. |

---

## Detailed Empirical Evidence

### Check 1: Source Code Static Analysis for Stubs and Dummies
- Pattern query `TODO` in `Sources/`: **0 matches**.
- Pattern query `FIXME` in `Sources/`: **0 matches**.
- Pattern query `fake` in `Sources/`: **0 matches**.
- Pattern query `unimplemented` in `Sources/`: **0 matches**.
- Pattern query `dummy` in `Sources/`:
  - `Sources/OmniCore/MachDockServer.swift`: Descriptive log/string identifier for `com.apple.dock.server` dummy Mach responder.
  - `Sources/omniblackd/main.swift`: CLI flag `--no-mach-dummy` and log output for Mach server.
  - `Sources/OmniCore/PhysicsEngine.swift`: `dummyRect = CGRect.zero` used as a placeholder rect within `animateAlpha` when only window opacity is animating without geometry alteration.
- Pattern query `mock` in `Sources/`:
  - Isolated strictly to `OMNIBLACK_MOCK_TOUCH` in `HardwareTouchListener.swift` and `OmniBridge.c`, providing synthetic contact frame simulation for headless CI/unit tests where hardware touchpads are absent.

### Check 2: Zero Public AXUIElement and AppKit Window Mutations
- Grep scan for `AXUIElementSetAttributeValue`:
  - Only present in legacy compatibility shims `OmniBridge_SetWindowPosition`, `OmniBridge_SetWindowSize`, `OmniBridge_FocusWindow`. None of these shims are referenced or invoked by `OmniCore` or `omniblackd`.
  - Ingestion inspection: `LiveEventCoordinator.swift` uses `AXObserver` and `AXUIElementCopyAttributeValue` strictly for read-only event observation (window creation, destruction, title changes).
- Grep scan for `AXUIElementPerformAction`:
  - Only present in legacy compatibility shim `OmniBridge_RaiseWindow`. Not called in any production Swift path.
- AppKit Mutation Scan:
  - Client application windows are never wrapped in `NSWindow` or mutated via AppKit.
  - Only internal OmniBlack overlay windows inherit from `NSWindow`/`NSPanel`: `SpecialWorkspaceBackdropPanel`, `HardwareBorderWindow`, `StatusBarWindow`, `DesktopShellWindow`.
  - Process fronting and window raising: `LiveWindowManager.activateProcessAndWindow` invokes `_SLPSSetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)` and `OmniBridge_SetSpaceFrontPSN`, completely replacing `NSRunningApplication.activate()` and `AXUIElementPerformAction(kAXRaiseAction)`.
  - Verified empirical test results from `Milestone1EmpiricalChallengerTests` and `RestrictedSPIParityTests`: `OmniBridge_GetAXMutationCount() == 0`.

### Check 3: Atomic SLSTransaction Batching
- Verified `WindowTransactionContext` in `Sources/OmniCore/WindowTransaction.swift`:
  - Wraps `OmniBridge_TransactionCreate`, `OmniBridge_TransactionSetWindowTransform`, `OmniBridge_TransactionSetWindowAlpha`, `OmniBridge_TransactionOrderWindow`, `OmniBridge_TransactionSetWindowSystemLevel`, `OmniBridge_TransactionSetWindowLockedBounds`, `OmniBridge_TransactionMoveWindowWithGroup`, and `OmniBridge_TransactionCommit`.
- In `Sources/OmniCore/LiveWindowManager.swift`:
  - Layout updates, scratchpad state transitions, window destruction cleanup, and display migrations execute within `connection.withTransaction(synchronous: false) { txn in ... }`.
- In `Sources/OmniCore/CompositorAnimationLoop.swift`:
  - Line 300 batches all window visual transforms, alpha changes, and the active hardware border window transform into a single `conn.withTransaction(synchronous: false)` commit per 120Hz display link frame.

### Check 4: SpecialWorkspaceBackdropPanel Verification
- Definition in `Sources/OmniCore/SpecialWorkspaceManager.swift`:
  ```swift
  @MainActor
  public final class SpecialWorkspaceBackdropPanel: NSPanel {
      public init(frame: NSRect, dimAlpha: CGFloat = 0.4) {
          super.init(
              contentRect: frame,
              styleMask: [.borderless, .nonactivatingPanel],
              backing: .buffered,
              defer: false
          )
          self.isOpaque = false
          self.backgroundColor = NSColor.black.withAlphaComponent(dimAlpha)
          self.level = NSWindow.Level(2)
          self.ignoresMouseEvents = false
          self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
          self.hasShadow = false
      }
      public override var canBecomeKey: Bool { return false }
      public override var canBecomeMain: Bool { return false }
  }
  ```
- Ordering & Utilization:
  - Level 2 ordering: `self.level = NSWindow.Level(2)` and `panel.level = NSWindow.Level(Int(SpecialWorkspaceManager.backdropWindowLevel))` (value 2).
  - Floating windows are at Level 3 (`SpecialWorkspaceManager.floatingWindowLevel = 3`), so backdrop renders immediately beneath scratchpad windows and above tiled desktop windows.
  - Autoclose cleanup: In `LiveWindowManager.handleWindowDestroyed`, when `specialWorkspaceManager.removeWindow(wid)` reports `shouldClose: true`, `closeBackdrop(displayID: did)` is dispatched on `@MainActor`, executing `panel.orderOut(nil)`. Focus is simultaneously restored to `previousNormalWindow(on: did)`.
  - Screen resize handling: `syncBackdropPanelGeometry(displayID:bounds:)` updates `panel.setFrame(bounds, display: true)` synchronously if already on `@MainActor` or asynchronously via `Task { @MainActor in ... }`. Orphan panels on disconnected displays are pruned via `cleanupDisconnectedBackdrops(activeDisplays:)`.
  - Focus theft prevention: `canBecomeKey = false` and `canBecomeMain = false` ensure the backdrop panel never steals key focus from client application windows or scratchpads.

### Check 5: Build and Test Execution Proof
1. `swift build`:
   ```text
   Building for debugging...
   Build complete! (0.75 secs.)
   Exit code: 0
   Warnings: 0
   Errors: 0
   ```
2. `swift build -c release`:
   ```text
   Building for production...
   Build complete! (16.83 secs.)
   Exit code: 0
   Warnings: 0
   Errors: 0
   ```
3. `swift test --no-parallel`:
   ```text
   ✔ Test run with 782 tests in 80 suites passed after 29.270 seconds.
   Exit code: 0
   Failures: 0
   ```
4. `swift test --filter Milestone3BackdropAndLifecycleChallengerTests`:
   ```text
   ◇ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" started.
   ✔ Test "BackdropStress: 100 rapid open/close toggles preserve level 2 and visibility invariants" passed after 0.142 seconds.
   ✔ Test "BackdropStress: Rapid multi-display migration churn (1 -> 2 -> 1) 50 times updates frame and level" passed after 0.021 seconds.
   ✔ Test "BackdropStress: Simultaneous special workspaces on distinct displays operate independently" passed after 0.010 seconds.
   ✔ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" passed after 0.023 seconds.
   ✔ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" passed after 0.002 seconds.
   ✔ Test "ExitPhysicsStress: Rapid burst of 200 window closures steps to completion with zero stalled springs" passed after 2.420 seconds.
   ✔ Test "ExitPhysicsStress: Settle hook handles re-entrant destruction safely" passed after 0.002 seconds.
   ✔ Test "ScratchpadReentrancy: Rapid close and immediate reopen before equilibrium preserves window visibility" passed after 0.001 seconds.
   ✔ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" passed after 2.626 seconds.
   ✔ Test run with 8 tests in 1 suite passed after 2.626 seconds.
   Exit code: 0
   ```
5. `swift test --filter Milestone3`:
   ```text
   ✔ Suite "OmniCore Milestone M3 Challenger: Animation Styles & Unmapping Exit Physics Suite" passed after 1.331 seconds.
   ✔ Suite "Milestone M3 Challenger: Rules, Scratchpad & TOML Deep Stress" passed after 1.822 seconds.
   ✔ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" passed after 2.779 seconds.
   ✔ Test run with 43 tests in 3 suites passed after 2.779 seconds.
   Exit code: 0
   ```

---

## Verdict

**CLEAN**

Milestone M3 Iteration 3 fully satisfies all functional, architectural, and integrity criteria. All previous challenger failures have been definitively remediated. Zero stubs, zero AX mutations, zero concurrency violations, and zero test regressions exist in the repository.
