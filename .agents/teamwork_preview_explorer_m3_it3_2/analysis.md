# Deep-Dive Investigation: Display Geometry & Screen Parameter Update Handling for SpecialWorkspaceBackdropPanel

**Target Subsystem**: `Sources/OmniCore/LiveWindowManager.swift` & `Sources/OmniCore/SpecialWorkspaceManager.swift`  
**Investigation Profile**: Milestone 3 Remediation (Iteration 3) — Display Geometry, Lifecycle & Backdrop Panelling  
**Investigator**: `teamwork_preview_explorer_m3_it3_2`  
**Date**: 2026-09-22T04:52:00Z  

---

## 1. Executive Summary

Milestone M3 Iteration 2 gate evaluation was blocked by failures in `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift`. Specifically:
1. `testScreenParametersChangedUpdatesBackdropPanelFrame` fails because neither `handleScreenParametersChanged` nor `setDisplayTilingArea` updates the `frame` of active `SpecialWorkspaceBackdropPanel` instances. When display parameters change, the dimming backdrop panel remains frozen at its initial geometry (`(0.0, 32.0, 1920.0, 1048.0)` instead of resizing to `(0.0, 0.0, 2560.0, 1440.0)`).
2. `testAutocloseOnWindowDestructionCleansUpBackdrop` fails because `handleWindowDestroyed` invokes `toggleSpecialWorkspace` after `removeWindow` already cleared the active special mapping, inadvertently re-opening the special workspace and failing to order out the backdrop panel.
3. Disconnected displays are never purged from `displayTilingAreas`, `activeWorkspaces`, or `backdropPanels`, leaving orphaned NSPanel objects in WindowServer.

This investigation delivers the precise architectural design, method signatures, Swift 6 strict concurrency patterns, and line-level edits required to resolve display geometry updates, handle display disconnection/reconfiguration, and guarantee that all challenger tests pass cleanly.

---

## 2. Examination of Existing Code

### 2.1 `setDisplayTilingArea` (`Sources/OmniCore/LiveWindowManager.swift:634-640`)

```swift
/// Sets explicit display area.
public func setDisplayTilingArea(_ area: CGRect, for displayID: CGDirectDisplayID) {
    lock.lock()
    defer { lock.unlock() }
    displayTilingAreas[displayID] = area
    engine.setDisplayArea(area, for: displayID)
    niriEngine.setDisplayArea(area, for: displayID)
}
```

#### Observations:
- **Locking**: Acquires `lock` (`NSRecursiveLock`).
- **Engines updated**: Informs Dwindle (`engine`) and Niri (`niriEngine`).
- **Defect**: Zero interaction with `backdropPanels[displayID]`. If a special workspace is already visible on `displayID`, its `SpecialWorkspaceBackdropPanel` retains stale bounds.

### 2.2 `handleScreenParametersChanged` (`Sources/OmniCore/LiveWindowManager.swift:1110-1125`)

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

#### Observations:
- **Branching**:
  - If `newBounds != nil`: delegates to `setDisplayTilingArea(explicit, for: displayID)`.
  - If `newBounds == nil`: delegates to `refreshDisplayGeometries()`.
- **Layout**: Invokes `applyLayoutToDisplay(displayID:workspaceID:animated:)`.
- **Defect**: Neither branch updates `backdropPanels[displayID]`. Furthermore, `applyLayoutToDisplay` only positions managed tiled windows in the normal workspace; it does not touch special workspace scratchpads or backdrops.

### 2.3 `refreshDisplayGeometries` (`Sources/OmniCore/LiveWindowManager.swift:560-612`)

```swift
public func refreshDisplayGeometries() {
    lock.lock()
    defer { lock.unlock() }

    var displayIDs = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    if CGGetActiveDisplayList(16, &displayIDs, &count) == .success && count > 0 {
        for i in 0..<Int(count) {
            let did = displayIDs[i]
            let bounds = CGDisplayBounds(did)
            let usable = Self.calculateUsableTilingArea(
                displayBounds: bounds,
                hasStatusBar: hasStatusBar,
                statusBarHeight: statusBarHeight,
                menuBarHeight: menuBarHeight
            )
            displayTilingAreas[did] = usable
            engine.setDisplayArea(usable, for: did)
            niriEngine.setDisplayArea(usable, for: did)
        }
    } else {
        // Fallback for non-GUI / test environments
        let defaultBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let usable = Self.calculateUsableTilingArea(
            displayBounds: defaultBounds,
            hasStatusBar: hasStatusBar,
            statusBarHeight: statusBarHeight,
            menuBarHeight: menuBarHeight
        )
        displayTilingAreas[0] = usable
        engine.setDisplayArea(usable, for: 0)
        niriEngine.setDisplayArea(usable, for: 0)
    }
    ...
```

#### Observations:
- **Display Enumeration**: Queries `CGGetActiveDisplayList(16, &displayIDs, &count)`.
- **Usable Area Calculation**: Calls `Self.calculateUsableTilingArea(displayBounds:hasStatusBar:statusBarHeight:menuBarHeight:)`.
- **Defect 1**: Does not update active backdrop panels for reconfigured displays.
- **Defect 2**: Fails to detect disconnected displays. If a display previously in `displayTilingAreas` is not returned by `CGGetActiveDisplayList`, its dictionary entry persists indefinitely.
- **Defect 3**: Does not dismiss or clean up backdrop panels belonging to disconnected displays.

### 2.4 Existing Backdrop Panel Lifecycle (`Sources/OmniCore/LiveWindowManager.swift:440-481`)

```swift
#if canImport(AppKit)
    @MainActor
    public private(set) var backdropPanels: [CGDirectDisplayID: SpecialWorkspaceBackdropPanel] = [:]

    @MainActor
    public func backdropPanel(for displayID: CGDirectDisplayID) -> SpecialWorkspaceBackdropPanel? {
        return backdropPanels[displayID]
    }

    @MainActor
    private func showBackdrop(displayID: CGDirectDisplayID, bounds: CGRect) {
        let panel: SpecialWorkspaceBackdropPanel
        if let existing = backdropPanels[displayID] {
            panel = existing
            panel.setFrame(bounds, display: true)
        } else {
            panel = SpecialWorkspaceBackdropPanel(frame: bounds, dimAlpha: 0.4)
            backdropPanels[displayID] = panel
        }
        panel.level = NSWindow.Level(Int(SpecialWorkspaceManager.backdropWindowLevel))
        panel.orderFrontRegardless()
    }

    @MainActor
    private func closeBackdrop(displayID: CGDirectDisplayID) {
        if let panel = backdropPanels[displayID] {
            panel.orderOut(nil)
        }
    }

    @MainActor
    private func migrateBackdrop(from fromDisplay: CGDirectDisplayID, to toDisplay: CGDirectDisplayID, bounds: CGRect) {
        if let panel = backdropPanels.removeValue(forKey: fromDisplay) {
            panel.setFrame(bounds, display: true)
            panel.level = NSWindow.Level(Int(SpecialWorkspaceManager.backdropWindowLevel))
            panel.orderFrontRegardless()
            backdropPanels[toDisplay] = panel
        } else {
            showBackdrop(displayID: toDisplay, bounds: bounds)
        }
    }
#endif
```

#### Observations:
- `backdropPanels` is `@MainActor` isolated.
- `SpecialWorkspaceBackdropPanel` is an `NSPanel` at `NSWindow.Level(2)` (`SpecialWorkspaceManager.backdropWindowLevel`).
- `setFrame(bounds, display: true)` is the established API used by `showBackdrop` and `migrateBackdrop`.
- Missing: A method to update the frame of an active backdrop panel when screen parameters change, and a method to tear down panels when displays disconnect.

---

## 3. Forensic Analysis: Where and How Backdrop Frames Must Be Updated

### 3.1 The Geometry Update Trigger Points

Backdrop frames must be updated whenever the usable display tiling area changes:

| Trigger Point | Function | Scope | Action Required |
|---|---|---|---|
| Explicit area override | `setDisplayTilingArea(_:for:)` | Single display (`displayID`) | Update `backdropPanels[displayID]?.setFrame(area, display: true)` |
| Explicit parameter change | `handleScreenParametersChanged(displayID:newBounds:animated:)` | Single display (`displayID`) | Delegates to `setDisplayTilingArea` (or updates directly) |
| Dynamic display reconfiguration | `refreshDisplayGeometries()` | All active displays | For each active `did`, update `backdropPanels[did]?.setFrame(usable, display: true)` |
| Fallback test environment | `refreshDisplayGeometries()` (fallback branch) | Display 0 | Update `backdropPanels[0]?.setFrame(usable, display: true)` |

### 3.2 Concurrency & Actor Isolation Requirements (Swift 6 Strict Concurrency)

Because `backdropPanels` is `@MainActor` isolated, while `LiveWindowManager` is an `@unchecked Sendable` class that can be called from arbitrary threads:

1. **Synchronous Execution on Main Thread**:
   In `@MainActor` unit tests (e.g. `testScreenParametersChangedUpdatesBackdropPanelFrame`), the test executes on `Thread.isMainThread == true`. Immediately after calling `wm.handleScreenParametersChanged(displayID: 1, newBounds: newArea, animated: false)`, the test synchronously asserts `#expect(panel?.frame == newArea)`.
   If the update were scheduled via an unawaited `Task { @MainActor in ... }`, the test assertion would run *before* the task executes, causing an immediate false failure.
   Therefore, when `Thread.isMainThread` is true, we **must** execute synchronously via `MainActor.assumeIsolated { ... }`.

2. **Asynchronous Execution on Background Threads**:
   In stress tests (e.g. `LiveWindowManagerConcurrencyTests.swift:108-118`), `handleScreenParametersChanged` is called concurrently from background threads.
   In that scenario, `Thread.isMainThread` is false, and calling `MainActor.assumeIsolated` would crash (`SIGTRAP: Incorrect actor executor`).
   Therefore, when `Thread.isMainThread` is false, we **must** schedule via `Task { @MainActor [weak self] in ... }`.

3. **Pattern**:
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

### 3.3 Coordinate System Handling

- OmniBlack calculates and stores display tiling areas in **Quartz coordinates** (top-left origin `(0, 0)`).
- In `LiveWindowManager`:
  - `calculateUsableTilingArea` returns `CGRect(x: displayBounds.origin.x, y: displayBounds.origin.y + topMargin, width: displayBounds.width, height: displayBounds.height - topMargin)`.
  - `showBackdrop(displayID:bounds:)` passes this rectangle directly to `panel.setFrame(bounds, display: true)`.
  - In `testScreenParametersChangedUpdatesBackdropPanelFrame`:
    `initialArea` is `CGRect(x: 0, y: 32, width: 1920, height: 1048)`.
    `newArea` is `CGRect(x: 0, y: 0, width: 2560, height: 1440)`.
  - `SpecialWorkspaceBackdropPanel`'s `frame` property reflects the exact `CGRect` set via `setFrame(_:display:)`.
- **Conclusion**: Coordinate values pass through directly without inversion or manual translation.

---

## 4. Display Disconnection & Reconfiguration Protocol

When displays are reconfigured (resolution change, rearrangement, or physical disconnection):

### 4.1 Reconfiguration (Displays Persist)
1. `CGGetActiveDisplayList` returns the active display IDs.
2. `displayTilingAreas[did]` is updated with the new usable area.
3. `updateBackdropPanelGeometry(displayID: did, bounds: usable)` updates the panel frame.
4. If a scratchpad window's center is outside the new bounds, `SpecialWorkspaceManager.migrateRect` recenters it.

### 4.2 Disconnection (Display Removed)
1. **Detection**:
   ```swift
   let activeIDs = Set(displayIDs[0..<Int(count)])
   let disconnectedDisplays = displayTilingAreas.keys.filter { !activeIDs.contains($0) }
   ```
2. **Backdrop Panel Teardown**:
   Any backdrop panel on a disconnected display must be ordered out and deallocated:
   ```swift
   @MainActor
   private func cleanupDisconnectedBackdrops(activeDisplays: Set<CGDirectDisplayID>) {
       let disconnected = backdropPanels.keys.filter { !activeDisplays.contains($0) }
       for did in disconnected {
           if let panel = backdropPanels.removeValue(forKey: did) {
               panel.orderOut(nil)
           }
       }
   }
   ```
3. **Internal State Cleanup**:
   ```swift
   for staleID in disconnectedDisplays {
       displayTilingAreas.removeValue(forKey: staleID)
       activeWorkspaces.removeValue(forKey: staleID)
   }
   ```
4. **Special Workspace State Purge**:
   In `SpecialWorkspaceManager`:
   Add `handleDisplayDisconnected(_ displayID: CGDirectDisplayID)`:
   ```swift
   public func handleDisplayDisconnected(_ displayID: CGDirectDisplayID) {
       lock.lock()
       defer { lock.unlock() }
       activeSpecialOnDisplay.removeValue(forKey: displayID)
       previousFocusedNormalWindow.removeValue(forKey: displayID)
   }
   ```
   If a special workspace was active on the disconnected display, ordering out its backdrop and purging its active state ensures the workspace can be cleanly reopened on the remaining monitor without collision.

---

## 5. Autoclose Synergy: Fixing Finding 1 (`handleWindowDestroyed`)

To ensure full test suite compliance across `Milestone3BackdropAndLifecycleChallengerTests.swift`:

In `LiveWindowManager.swift:1028-1035`:
```swift
// Replace:
if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
    _ = specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)
}

// With:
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
    if let restoreFocus = specialWorkspaceManager.previousNormalWindow(on: did) {
        handleWindowFocused(wid: restoreFocus)
    }
}
```

Why this is required:
- `SpecialWorkspaceManager.removeWindow(wid)` already purged the workspace from `activeSpecialOnDisplay` when the last window was removed.
- Invoking `toggleSpecialWorkspace` caused `activeSpecialOnDisplay` to be re-populated with `special:<name>` (CASE 3: closed globally -> open).
- Directly calling `closeBackdrop(displayID: did)` dismisses the Level 2 panel immediately, satisfying `panel?.isVisible == false` and `activeSpecialWorkspace(for: 1) == nil`.

---

## 6. Proposed Code Changes (Exact Line Edits)

### Change 1: Add `@MainActor` Backdrop Helpers to `LiveWindowManager.swift`
**Target**: `Sources/OmniCore/LiveWindowManager.swift` (after line 480)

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

### Change 2: Update `setDisplayTilingArea` in `LiveWindowManager.swift`
**Target**: `Sources/OmniCore/LiveWindowManager.swift:634-640`

```swift
    /// Sets explicit display area.
    public func setDisplayTilingArea(_ area: CGRect, for displayID: CGDirectDisplayID) {
        lock.lock()
        displayTilingAreas[displayID] = area
        engine.setDisplayArea(area, for: displayID)
        niriEngine.setDisplayArea(area, for: displayID)
        lock.unlock()

        syncBackdropPanelGeometry(displayID: displayID, bounds: area)
    }
```

### Change 3: Update `refreshDisplayGeometries` in `LiveWindowManager.swift`
**Target**: `Sources/OmniCore/LiveWindowManager.swift:560-612`

```swift
    /// Recalculates usable tiling areas in Quartz coordinates for all active displays.
    public func refreshDisplayGeometries() {
        lock.lock()
        defer { lock.unlock() }

        var displayIDs = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        if CGGetActiveDisplayList(16, &displayIDs, &count) == .success && count > 0 {
            let activeIDs = Set(displayIDs[0..<Int(count)])
            for i in 0..<Int(count) {
                let did = displayIDs[i]
                let bounds = CGDisplayBounds(did)
                let usable = Self.calculateUsableTilingArea(
                    displayBounds: bounds,
                    hasStatusBar: hasStatusBar,
                    statusBarHeight: statusBarHeight,
                    menuBarHeight: menuBarHeight
                )
                displayTilingAreas[did] = usable
                engine.setDisplayArea(usable, for: did)
                niriEngine.setDisplayArea(usable, for: did)
                syncBackdropPanelGeometry(displayID: did, bounds: usable)
            }

            // Cleanup stale disconnected displays
            let disconnectedIDs = displayTilingAreas.keys.filter { !activeIDs.contains($0) }
            for staleID in disconnectedIDs {
                displayTilingAreas.removeValue(forKey: staleID)
                activeWorkspaces.removeValue(forKey: staleID)
                specialWorkspaceManager.handleDisplayDisconnected(staleID)
            }
#if canImport(AppKit)
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    cleanupDisconnectedBackdrops(activeDisplays: activeIDs)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.cleanupDisconnectedBackdrops(activeDisplays: activeIDs)
                }
            }
#endif
        } else {
            // Fallback for non-GUI / test environments
            let defaultBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
            let usable = Self.calculateUsableTilingArea(
                displayBounds: defaultBounds,
                hasStatusBar: hasStatusBar,
                statusBarHeight: statusBarHeight,
                menuBarHeight: menuBarHeight
            )
            displayTilingAreas[0] = usable
            engine.setDisplayArea(usable, for: 0)
            niriEngine.setDisplayArea(usable, for: 0)
            syncBackdropPanelGeometry(displayID: 0, bounds: usable)
        }
        ...
```

### Change 4: Add `handleDisplayDisconnected` to `SpecialWorkspaceManager.swift`
**Target**: `Sources/OmniCore/SpecialWorkspaceManager.swift` (after line 205)

```swift
    /// Purges active special workspaces and focus memory for a disconnected display.
    public func handleDisplayDisconnected(_ displayID: CGDirectDisplayID) {
        lock.lock()
        defer { lock.unlock() }
        activeSpecialOnDisplay.removeValue(forKey: displayID)
        previousFocusedNormalWindow.removeValue(forKey: displayID)
    }
```

---

## 7. Verification Method

1. Run the failing challenger suite:
   ```bash
   swift test --filter Milestone3BackdropAndLifecycleChallengerTests
   ```
   **Expected**: 7/7 tests pass, including:
   - `testScreenParametersChangedUpdatesBackdropPanelFrame`
   - `testAutocloseOnWindowDestructionCleansUpBackdrop`
   - `testRapidBackdropOpenClose100Cycles`
   - `testRapidMultiDisplayMigrationChurn`
   - `testSimultaneousSpecialWorkspacesIndependentBackdrops`
   - `testRapidBurst200WindowClosures`
   - `testReentrantDestructionDuringSettleHook`

2. Run concurrency and animated layout suites:
   ```bash
   swift test --filter LiveWindowManagerConcurrencyTests
   swift test --filter AnimatedLayoutCommitTests
   ```
   **Expected**: 0 concurrency deadlocks, 0 race conditions.

3. Verify strict concurrency and clean build:
   ```bash
   swift build -Xswiftc -warnings-as-errors
   swift build -c release
   ```
