# Handoff Report — Milestone M3 Display Geometry & Backdrop Lifecycle Investigation

**Agent**: `teamwork_preview_explorer_m3_it3_2`  
**Role**: Explorer & Root Cause Investigator  
**Subsystem**: `Sources/OmniCore/LiveWindowManager.swift` & `Sources/OmniCore/SpecialWorkspaceManager.swift`  
**Date**: 2026-09-22T04:54:00Z  
**Verdict**: **INVESTIGATION_COMPLETE**

---

## 1. Observation

### O1. Failing Test Execution in Milestone3BackdropAndLifecycleChallengerTests
Command executed:
```bash
swift test --filter Milestone3BackdropAndLifecycleChallengerTests
```
Verbatim output:
```text
◇ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" started.
✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:202:9: Expectation failed: panel?.frame == newArea
↳ Backdrop panel frame must be updated when screen parameters / display tiling area changes
↳ panel?.frame == newArea → false
↳   panel?.frame → (0.0, 32.0, 1920.0, 1048.0)
↳     some → (0.0, 32.0, 1920.0, 1048.0)
↳   newArea → (0.0, 0.0, 2560.0, 1440.0)
✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" failed after 0.006 seconds with 1 issue.
◇ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" started.
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:179:9: Expectation failed: wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil
↳ Special workspace must be closed when its last window is destroyed
↳ wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil → false
↳   wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) → "special:scratch"
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:181:9: Expectation failed: panel?.isVisible == false
↳ Backdrop panel MUST be ordered out when special workspace autocloses on window destruction
↳ panel?.isVisible == false → false
↳   panel?.isVisible → true
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" failed after 0.022 seconds with 2 issues.
```

### O2. Source Inspection of Display Parameter Handling Sites
1. In `Sources/OmniCore/LiveWindowManager.swift:634-640` (`setDisplayTilingArea`):
   ```swift
   public func setDisplayTilingArea(_ area: CGRect, for displayID: CGDirectDisplayID) {
       lock.lock()
       defer { lock.unlock() }
       displayTilingAreas[displayID] = area
       engine.setDisplayArea(area, for: displayID)
       niriEngine.setDisplayArea(area, for: displayID)
   }
   ```
   Zero code references `backdropPanels[displayID]`.
2. In `Sources/OmniCore/LiveWindowManager.swift:1110-1125` (`handleScreenParametersChanged`):
   ```swift
   public func handleScreenParametersChanged(
       displayID: CGDirectDisplayID,
       newBounds: CGRect? = nil,
       animated: Bool = false
   ) {
       lock.lock()
       defer { lock.unlock() }

       if let explicit = newBounds {
           setDisplayTilingArea(explicit, for: displayID)
       } else {
           refreshDisplayGeometries()
       }
       let ws = activeWorkspace(for: displayID)
       applyLayoutToDisplay(displayID: displayID, workspaceID: ws, animated: animated)
   }
   ```
   Neither `setDisplayTilingArea` nor `refreshDisplayGeometries` touches `backdropPanels`.
3. In `Sources/OmniCore/LiveWindowManager.swift:560-612` (`refreshDisplayGeometries`):
   - Only updates `displayTilingAreas`, `engine`, and `niriEngine`.
   - Never removes disconnected displays from `displayTilingAreas` or `activeWorkspaces`.
   - Never orders out or removes backdrop panels for disconnected displays.
4. In `Sources/OmniCore/LiveWindowManager.swift:440-481`:
   - `backdropPanels` is `@MainActor public private(set) var backdropPanels: [CGDirectDisplayID: SpecialWorkspaceBackdropPanel] = [:]`.
   - `showBackdrop` and `migrateBackdrop` use `panel.setFrame(bounds, display: true)` at `NSWindow.Level(2)`.
   - No method exists to update `panel.frame` during runtime display geometry changes.

### O3. Source Inspection of Concurrency Callers
In `Tests/OmniCoreTests/LiveWindowManagerConcurrencyTests.swift:110-117`:
`manager.handleScreenParametersChanged(displayID: 1, newBounds: bounds, animated: false)` is called concurrently inside background tasks (`group.addTask`).

---

## 2. Logic Chain

1. **Root Cause of Geometry Failure (Referencing O1, O2.1, O2.2, O2.4)**:
   - When `makeLiveManager(disp1Area: initialArea)` is called in the test, `disp1Area` is `(0, 32, 1920, 1048)`.
   - `toggleSpecialWorkspace` opens the scratchpad and creates `backdropPanels[1]` with `frame = initialArea`.
   - `handleScreenParametersChanged(displayID: 1, newBounds: newArea, animated: false)` is called with `newArea = (0, 0, 2560, 1440)`.
   - As observed in O2.1 and O2.2, `setDisplayTilingArea` only updates `displayTilingAreas[1] = newArea`, leaving `backdropPanels[1].frame` untouched at `(0, 32, 1920, 1048)`.
   - As observed in O1, `#expect(panel?.frame == newArea)` fails with `(0.0, 32.0, 1920.0, 1048.0) != (0.0, 0.0, 2560.0, 1440.0)`.

2. **Actor Isolation Trap (Referencing O2.4, O3)**:
   - `backdropPanels` is isolated to `@MainActor`.
   - If the worker uses `Task { @MainActor [weak self] in ... }` unconditionally, `@MainActor` unit tests executing synchronously will assert `panel?.frame == newArea` *before* the async Task runs on the runloop.
   - Conversely, if the worker uses `MainActor.assumeIsolated { ... }` unconditionally, concurrent tests invoking `handleScreenParametersChanged` on background threads (O3) will crash with `SIGTRAP`.
   - Therefore, the synchronization mechanism must branch:
     - `if Thread.isMainThread { MainActor.assumeIsolated { ... } }` (synchronous execution for tests & UI thread)
     - `else { Task { @MainActor [weak self] in ... } }` (thread-safe dispatch for background tasks)

3. **Display Disconnection Leak (Referencing O2.3, O2.4)**:
   - In `refreshDisplayGeometries()`, `CGGetActiveDisplayList` returns the active display set `activeIDs`.
   - Any `did` in `displayTilingAreas.keys` or `backdropPanels.keys` not in `activeIDs` represents a disconnected display.
   - Leaving these panels in `backdropPanels` causes WindowServer resource leaks and leaves stale windows floating offscreen.
   - Panels for disconnected displays must be dismissed (`panel.orderOut(nil)`) and removed from `backdropPanels`.
   - Stale display IDs must also be purged from `displayTilingAreas`, `activeWorkspaces`, and `SpecialWorkspaceManager`.

4. **Coordinate Consistency**:
   - `LiveWindowManager` uses Quartz coordinates directly for `displayTilingAreas` and window bounds.
   - `showBackdrop` and `migrateBackdrop` pass `bounds` directly to `panel.setFrame(bounds, display: true)`.
   - No coordinate inversion or translation is required; passing the new area directly to `panel.setFrame(area, display: true)` satisfies all invariants.

---

## 3. Caveats

- Tests in `Milestone3BackdropAndLifecycleChallengerTests.swift` execute on macOS without a secondary physical hardware display; multi-display behavior is validated via virtual display IDs (`1`, `2`) and simulated coordinate rectangles.
- No other caveats.

---

## 4. Conclusion

**Resolution Plan for Worker**:

1. In `Sources/OmniCore/LiveWindowManager.swift`:
   - Add `@MainActor` helper methods:
     ```swift
     #if canImport(AppKit)
     @MainActor
     private func updateBackdropPanelGeometry(displayID: CGDirectDisplayID, bounds: CGRect) {
         if let panel = backdropPanels[displayID] {
             panel.setFrame(bounds, display: true)
         }
     }

     @MainActor
     private func cleanupDisconnectedBackdrops(activeDisplays: Set<CGDirectDisplayID>) {
         let disconnected = backdropPanels.keys.filter { !activeDisplays.contains($0) }
         for did in disconnected {
             if let panel = backdropPanels.removeValue(forKey: did) {
                 panel.orderOut(nil)
             }
         }
     }
     #endif
     ```
   - Add dispatch helper:
     ```swift
     private func syncBackdropPanelGeometry(displayID: CGDirectDisplayID, bounds: CGRect) {
     #if canImport(AppKit)
         if Thread.isMainThread {
             MainActor.assumeIsolated {
                 updateBackdropPanelGeometry(displayID: displayID, bounds: bounds)
             }
         } else {
             Task { @MainActor [weak self] in
                 self?.updateBackdropPanelGeometry(displayID: displayID, bounds: bounds)
             }
         }
     #endif
     }
     ```
   - In `setDisplayTilingArea(_:for:)`: invoke `syncBackdropPanelGeometry(displayID: displayID, bounds: area)`.
   - In `refreshDisplayGeometries()`: invoke `syncBackdropPanelGeometry` for active displays and clean up disconnected displays.
   - In `handleWindowDestroyed`: replace `toggleSpecialWorkspace` with `closeBackdrop(displayID: did)` on `@MainActor` when `specialInfo.shouldClose` is true.

2. In `Sources/OmniCore/SpecialWorkspaceManager.swift`:
   - Add `handleDisplayDisconnected(_ displayID: CGDirectDisplayID)` to purge active mappings.

Full detailed analysis and exact line edits are recorded in `.agents/teamwork_preview_explorer_m3_it3_2/analysis.md`.

---

## 5. Verification Method

To independently verify the proposed fix:
1. Run the challenger suite:
   ```bash
   swift test --filter Milestone3BackdropAndLifecycleChallengerTests
   ```
   **Expected Result**: All 7 tests pass (0 failures).
2. Run concurrency and animated layout suites:
   ```bash
   swift test --filter LiveWindowManagerConcurrencyTests
   swift test --filter AnimatedLayoutCommitTests
   ```
   **Expected Result**: All tests pass with 0 warnings and 0 data races.
3. Invalidation Condition: If `panel?.frame == newArea` fails or crashes occur under concurrency, the MainActor synchronization branch or coordinate parameter is invalid.
