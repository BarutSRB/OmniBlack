## 2026-09-22T04:52:45Z
You are teamwork_preview_worker_m3_it3.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_it3
Authoritative user request: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under header ## 2026-09-22T03:40:31Z)
Authoritative feature roadmap: /Users/barut/OmniBlack/PROJECT.md

Detailed architectural and remediation reports prepared for you:
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_1/handoff.md (Autoclose inversion & backdrop leak fix)
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_2/handoff.md (Display geometry & screen parameter sync)
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_3/handoff.md (Rapid scratchpad re-entrancy & settle protection)
- Forensic Auditor Report: /Users/barut/OmniBlack/.agents/teamwork_preview_auditor_m3_it2/handoff.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Your Mission:
Implement the complete Iteration 3 remediation for Milestone M3 across `LiveWindowManager.swift`, `SpecialWorkspaceManager.swift`, and `PhysicsEngine.swift`.

Exclusive File Write Ownership:
- Sources/OmniCore/LiveWindowManager.swift
- Sources/OmniCore/SpecialWorkspaceManager.swift
- Sources/OmniCore/PhysicsEngine.swift
- Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift

Specific Implementation Instructions:
1. Autoclose & Backdrop Leak Fix in `Sources/OmniCore/LiveWindowManager.swift`:
   - In `handleWindowDestroyed(wid:)` (lines 1028-1035):
     - When `specialInfo.shouldClose` is true, do NOT invoke `toggleSpecialWorkspace`.
     - Invoke `closeBackdrop(displayID: did)` on `@MainActor` (using `Thread.isMainThread ? MainActor.assumeIsolated : Task { @MainActor in }`).
     - Restore focus to `specialWorkspaceManager.previousNormalWindow(on: did)` if present, and clear it via `specialWorkspaceManager.clearPreviousNormalWindow(on: did)`.
2. Display Geometry & Screen Parameters Synchronization:
   - In `Sources/OmniCore/LiveWindowManager.swift`:
     - Add helper `private func syncBackdropPanelGeometry(displayID: CGDirectDisplayID, bounds: CGRect)` that updates `backdropPanels[displayID]?.setFrame(bounds, display: true)` safely on `@MainActor`.
     - Add helper `cleanupDisconnectedBackdrops(activeDisplays: Set<CGDirectDisplayID>)` on `@MainActor`.
     - Call `syncBackdropPanelGeometry` inside `setDisplayTilingArea(_:for:)` and `refreshDisplayGeometries()`.
   - In `Sources/OmniCore/SpecialWorkspaceManager.swift`:
     - Add `clearPreviousNormalWindow(on displayID: CGDirectDisplayID) -> WindowID?` under lock.
     - Add `handleDisplayDisconnected(_ displayID: CGDirectDisplayID)` under lock.
3. Rapid Scratchpad Toggle Re-entrancy & Settle Protection:
   - In `Sources/OmniCore/LiveWindowManager.swift:2292` (`case .open`):
     - Cancel any in-flight animations and purge pending settle handlers for reopening scratchpad windows: `physics.cancelAnimation(wid: wid)`.
     - Resolve target entrance rect from `physicalBounds(for: wid) ?? currentVisualRect(for: wid) ?? ...`.
   - In `Sources/OmniCore/LiveWindowManager.swift:2362` (`case .close`):
     - Inside `physics.onSettle(wid:)`, verify that the window is still supposed to be closed (check if `displayHostingSpecial` is non-nil for the window's special workspace, and abort ordering out if reopened).
   - In `Sources/OmniCore/PhysicsEngine.swift:208` (`animateWindow`):
     - Remove lingering settle handler: `settleHandlers.removeValue(forKey: wid)` when retargeting an active frame.
4. Add the Re-entrancy Challenger Test:
   - In `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift`: add `testRapidScratchpadCloseAndReopenBeforeEquilibrium` from explorer 3's handoff.
5. Verification Commands:
   - Run `swift build` and `swift build -c release` ensuring 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).
   - Run `swift test --filter Milestone3BackdropAndLifecycleChallengerTests` ensuring all 8 tests pass.
   - Run full repository test suite: `swift test --no-parallel` ensuring 100% of tests pass cleanly.
6. Write your comprehensive handoff report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_it3/handoff.md`.
7. Send a brief message to parent pointing to your handoff report.
