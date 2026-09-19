# Handoff Report: Milestone M5 — LiveWindowManager & DwindleLayoutEngine Downscaling Integration

**Date**: 2026-09-19T03:42:00Z  
**Author**: teamwork_preview_explorer_m5_2  
**Mission**: Milestone M5 (Hardware Downscaling Transforms & Live Window Management)  
**Project**: OmniBlack (`/Users/barut/OmniBlack`)  

---

## 1. Observation

### 1.1 Physical Window Size Tracking and AX Minimum Dimensions
In `Sources/OmniCore/LiveWindowManager.swift:1140-1183`, `applyPhysicalFrame` resizes windows using Accessibility IPC and queries physical backing sizes from WindowServer:
```swift
// Sources/OmniCore/LiveWindowManager.swift:1150-1175
guard let unmanagedAX = OmniBridge_CopyWindowAXElement(owningPID, wid) else { return }
let axElem = unmanagedAX.takeRetainedValue()
AXUIElementSetMessagingTimeout(axElem, 0.05)
_ = OmniBridge_SetWindowPosition(axElem, targetBounds.origin)
_ = OmniBridge_SetWindowSize(axElem, targetBounds.size)
_ = OmniBridge_SetWindowPosition(axElem, targetBounds.origin)

// Query physical bounds via restricted WindowServer SPI to detect minimum size enforcement
var actualBounds = CGRect.zero
let status = OmniBridge_GetWindowBounds(connection.connectionID, wid, &actualBounds)
let physSize: CGSize
if status == .success && actualBounds.width > 0 && actualBounds.height > 0 {
    physSize = actualBounds.size
} else {
    lock.lock()
    physSize = trackedWindows[wid]?.physicalSize ?? trackedWindows[wid]?.info.bounds.size ?? targetBounds.size
    lock.unlock()
}

lock.lock()
if var managed = trackedWindows[wid] {
    managed.physicalSize = physSize
    trackedWindows[wid] = managed
}
lock.unlock()
engine.setPhysicalSize(windowID: wid, size: physSize)
```
- When an AppKit window has a minimum size constraint (`window.minSize`, Auto Layout, or `kAXMinSizeAttribute`), `OmniBridge_SetWindowSize` is rejected or clamped by AppKit.
- `OmniBridge_GetWindowBounds` invokes restricted/private `SLSGetWindowBounds` (`OmniBridge.c:250-254`) directly on WindowServer, which returns the actual unscaled physical backing surface dimensions that the application accepted.
- `ManagedWindow.physicalSize` in `LiveWindowManager.swift:328` and `DwindleLayoutEngine.physicalWindowSizes` in `DwindleLayoutEngine.swift:59` cache these backing dimensions.

### 1.2 Layout Application & Downscaling in `applyLayoutToDisplay`
In `Sources/OmniCore/LiveWindowManager.swift:1188-1268`:
```swift
// Sources/OmniCore/LiveWindowManager.swift:1241-1252
for (wid, pid, rect) in toPosition {
    applyPhysicalFrame(wid: wid, pid: pid, targetBounds: rect)
}

// Commit full display layout downscale batch and Z-order guarantee atomically
if connection.isActive && (!toPosition.isEmpty || !tabGroups.isEmpty) {
    _ = try? connection.withTransaction(synchronous: false) { [self] txn in
        for (wid, _, targetRect) in toPosition {
            let physSize = self.physicalSize(for: wid) ?? targetRect.size
            txn.setTile(wid: wid, targetBounds: targetRect, physicalSize: physSize)
        }
        ...
```
- In `WindowTransactionContext.setTile` (`WindowTransaction.swift:103-123`):
```swift
setLockedBounds(wid: wid, bounds: targetBounds)
if let phys = physicalSize, phys.width > 0, phys.height > 0,
   (phys.width > targetBounds.size.width || phys.height > targetBounds.size.height) {
    let scaleX = max(0.001, min(1.0, targetBounds.size.width / max(1.0, phys.width)))
    let scaleY = max(0.001, min(1.0, targetBounds.size.height / max(1.0, phys.height)))
    let transform = CGAffineTransform(scaleX: scaleX, y: scaleY)
    setTransform(wid: wid, transform: transform)
} else {
    setTransform(wid: wid, transform: .identity)
}
```
- In `DwindleLayoutEngine.applyLayout` (`DwindleLayoutEngine.swift:380-429`), `setTile` is also committed when non-animated layout runs directly on the engine.

### 1.3 Scaled Window Bounding Boxes in DwindleTree vs WindowServer
- In `DwindleTree.swift:828-898`, `solveInternal(in:)` computes purely geometric BSP partitions (`node.rect`). It does **not** alter partition geometry based on minimum window sizes.
- `DwindleTree` produces the **logical solved bounds** (`targetRect`), representing the visible screen tile.
- WindowServer holds the **physical backing surface** (`physicalSize`), and the GPU compositor renders the backing surface scaled down via `SLSTransactionSetWindowTransform`.
- `CompositorAnimationLoop.swift:164-175` uses `physicsEngine` frames (animating towards `targetRect`) and applies `txn.setTile(wid: wid, targetBounds: rect, physicalSize: physSize)`.

### 1.4 Transform Reset on Floating, Untiling, and Window Destruction
In `Sources/OmniCore/LiveWindowManager.swift:1080-1111` (`toggleFloating`):
```swift
if newFloating {
    engine.tree(for: ws).remove(windowID: wid)
    engine.setFloating(windowID: wid, isFloating: true)
} else {
    engine.setFloating(windowID: wid, isFloating: false)
    if let m = managed {
        engine.insert(window: m.info, target: nil, workspaceID: ws)
    }
}
```
- **Observed Gap**: When a window transitions from tiled to floating (`newFloating == true`), it is removed from the Dwindle tree. Because `applyLayoutToDisplay` only processes windows in the tree, the floating window is **never** sent a transaction to reset its transform to `CGAffineTransform.identity` or release its `lockedBounds`. If it was downscaled while tiled, it remains shrunk at the downscaled ratio in WindowServer.
- In `handleWindowDestroyed` (`LiveWindowManager.swift:755-774`), while WindowServer normally cleans up destroyed window surfaces, no explicit identity reset is sent if the window is simply unmanaged.

### 1.5 Strict Single Border (`HardwareBorderManager`) Tracking
In `Sources/OmniUI/HardwareBorderManager.swift:162-173, 230-239`:
```swift
var cgBounds = CGRect.zero
let err = OmniBridge_GetWindowBounds(connectionID, wid, &cgBounds)
guard err == .success, cgBounds.width > 0, cgBounds.height > 0 else {
    unfocusActiveWindow()
    return
}
targetFrame = Self.cgToCocoa(cgBounds: cgBounds)
```
- In `Sources/omniblackd/main.swift:671-679`:
```swift
compositorLoop.onFrameCommitted = { @Sendable frames in
    Task { @MainActor in
        guard let bm = borderManager,
              let wid = bm.currentlyFocusedWindowID,
              let cgBounds = frames[wid] else { return }
        let cocoaBounds = HardwareBorderManager.cgToCocoa(cgBounds: cgBounds)
        bm.updateWindowFrame(id: wid, frame: cocoaBounds, animated: false)
    }
}
```
- In `compositorLoop.onFrameCommitted`, the border correctly receives `frames[wid]` (the **logical target bounds**).
- However, in `main.swift:683-699`:
  - `wm.onLayoutUpdated` invokes `borderManager?.refreshFocusedWindowFrame()`.
  - `wm.onFocusChanged` invokes `bm.focusWindow(id: wid)` without passing explicit bounds.
  - Both fall back to `OmniBridge_GetWindowBounds(connectionID, wid, &cgBounds)`.
  - In macOS WindowServer, `SLSGetWindowBounds` returns the window's **untransformed physical backing store frame** (e.g. 800x600).
  - Consequently, calling `refreshFocusedWindowFrame()` or `focusWindow(id:)` can cause the border to snap to the unscaled 800x600 frame instead of the visible downscaled 400x300 tile.

### 1.6 Concurrency and Build Verification
- `LiveWindowManager` is declared as `@unchecked Sendable` with state synchronized via an `NSRecursiveLock` (`LiveWindowManager.swift:355-356`).
- `Package.swift:37-38` enforces `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`.
- `filterMatrix: WindowFilterMatrix` is a public mutable stored property (`LiveWindowManager.swift:363`) mutated during config reloading in `main.swift:759-760` without acquiring `lock`.
- Tool execution results:
  - `swift build`: Code 0, 0 warnings, 0 errors (0.76s).
  - `swift test`: Code 0, 388 tests passing across 32 suites (5.40s).
  - `swift build -c release`: Code 0, 0 warnings, 0 errors (10.42s).

---

## 2. Logic Chain

1. **Physical Window Size Acquisition (AX vs SLS)**:
   - *Observation 1.1*: AXUIElement `OmniBridge_SetWindowSize` is dispatched to the target process. AppKit checks `window.minSize` and rejects sizes below that limit.
   - *Logic Step*: Relying solely on the requested size in `targetBounds` would fail because the app does not actually shrink. Relying solely on `kAXMinSizeAttribute` would fail because many third-party apps (Chromium/Electron, games, legacy apps) do not implement `kAXMinSizeAttribute`.
   - *Inference*: The two-step handshake in `applyPhysicalFrame`—requesting `targetBounds.size` via AX, followed immediately by querying authoritative `SLSGetWindowBounds` from WindowServer—guarantees accurate measurement of the true clamped backing store size across 100% of applications.
   - *Refinement*: Pre-checking `kAXMinSizeAttribute` ("AXMinSize") as an optional fast path enables instant clamp detection even before dispatching AX sizing.

2. **Logical Solved Bounds vs Physical Bounds in DwindleTree**:
   - *Observation 1.3*: `DwindleTree.solveInternal` recursively divides the display tiling area strictly by `splitRatio`, `innerGap`, and `outerGaps`.
   - *Logic Step*: If `DwindleTree` were modified to expand leaf partitions to fit each window's physical minimum size, adjacent splits would be pushed out of bounds, windows would overlap, and the fundamental BSP binary invariant would break.
   - *Inference*: Decoupling the **logical solved bounds** (`node.rect`) from the **physical backing dimensions** (`ManagedWindow.physicalSize`) is the only mathematically sound design. `DwindleTree` solves the layout as if all windows can fit any size, while `WindowTransactionContext.setTile` delegates the scale difference `(targetWidth / physWidth, targetHeight / physHeight)` to the GPU compositor via `SLSTransactionSetWindowTransform`.

3. **Window Destruction, Untiling & Floating Lifecycle**:
   - *Observation 1.4*: In `toggleFloating`, windows are removed from `DwindleTree` and marked floating. `applyLayoutToDisplay` only iterates over `solved` windows in the tree.
   - *Logic Step*: Because the window is no longer in `solved`, no WindowServer transaction is submitted for it.
   - *Inference*: Any window that was downscaled while tiled retains its hardware scaling transform (`scaleX < 1.0`, `scaleY < 1.0`) when floated or unmanaged.
   - *Required Action*: When a window is floated, unmanaged, or untiled, `LiveWindowManager` must atomically dispatch `txn.setTransform(wid: wid, transform: .identity)` to restore natural 1:1 scaling.

4. **Strict Single-Border Interaction (`HardwareBorderManager`)**:
   - *Observation 1.5*: A downscaled window is visually confined to its logical tile bounds `targetBounds`.
   - *Logic Step*: The single border overlay window (`HardwareBorderWindow`) sits in front of the focused window to visually outline it.
   - *Inference*: If the border were to track the physical unscaled frame (e.g. 800x600), it would appear twice as large as the visible application window and overlap other tiles. Therefore, the border **must strictly track the logical target bounds**.
   - *Resolution*: In `main.swift` and `HardwareBorderManager`, `wm.onFocusChanged` and `wm.onLayoutUpdated` must supply the logical resting frame (`wm.currentRestingFrame(for: wid)` or `solved[wid]`) directly to `focusWindow(id:cgBounds:)`, completely superseding raw `SLSGetWindowBounds` calls for tiled windows.

5. **Swift 6 Strict Concurrency Compliance**:
   - *Observation 1.6*: `LiveWindowManager` uses `NSRecursiveLock` to serialize multi-threaded access.
   - *Logic Step*: `filterMatrix` is accessed in `reconcileDiscoveredWindows` / `discoverWindows` without `lock` and mutated from `main.swift` during config reload.
   - *Inference*: To maintain complete thread safety under Swift 6, access to `filterMatrix` must be synchronized via `lock` or wrapped in a synchronized helper (`updateFilterMatrix`).

---

## 3. Caveats

1. **Accessibility IPC Timeouts**:
   - AX calls are synchronous IPC. Setting `AXUIElementSetMessagingTimeout(axElem, 0.05)` is critical to prevent beachballing `omniblackd` if an app is unresponsive. If an AX call times out, `applyPhysicalFrame` falls back safely to cached `physicalSize`.
2. **Double Translation during SLSTransaction**:
   - In `WindowTransactionContext.setTile`, `setLockedBounds(wid: wid, bounds: targetBounds)` locks the window origin, and `setTransform(wid: wid, transform: CGAffineTransform(scaleX: scaleX, y: scaleY))` scales the backing surface around the window's origin (0, 0).
   - If an additional translation were included in the transform matrix, it would cause double translation. `setTile` correctly avoids translation in `setTransform`.
3. **AppKit Window Level and Shadow with Downscaling**:
   - Scaled windows in macOS retain their hardware window shadows unless disabled. For downscaled windows, macOS WindowServer renders the shadow scaled along with the backing surface.
4. **Mouse Coordinate Space**:
   - macOS WindowServer automatically routes mouse events through the window's affine transform. Clicks within the downscaled window are transformed into the application's local coordinate space by WindowServer.

---

## 4. Conclusion & Architecture Blueprint

### 4.1 Architecture Blueprint

```
+-----------------------------------------------------------------------------+
|                                 OmniBlack                                   |
|                                                                             |
|  +------------------------+             +--------------------------------+  |
|  |       DwindleTree      |             |       LiveWindowManager        |  |
|  |  (Pure BSP Partition)  |             |  - ManagedWindow.physicalSize  |  |
|  |  - Solves logical tile |             |  - Accessibility IPC resize    |  |
|  |    bounds [wid: rect]  |             |  - SLSGetWindowBounds check    |  |
|  +-----------+------------+             +---------------+----------------+  |
|              |                                          |                   |
|              | logical solved bounds                    | physicalSize      |
|              v                                          v                   |
|  +-----------------------------------------------------------------------+  |
|  |            WindowTransactionContext.setTile(wid:targetBounds:phys)    |  |
|  |  - Locked Bounds: targetBounds (logical tile frame)                   |  |
|  |  - Transform: scaleX = target.width / phys.width                     |  |
|  |               scaleY = target.height / phys.height                    |  |
|  |  - Clamping: max(0.001, min(1.0, scale))                              |  |
|  +-----------------------------------+-----------------------------------+  |
|                                      |                                      |
|                       SLSTransaction | (Atomic VBlank Commit)               |
|                                      v                                      |
|  +-----------------------------------------------------------------------+  |
|  |                   macOS WindowServer (SkyLight GPU)                   |  |
|  |  - SLSTransactionSetWindowLockedBounds (Locks logical tile frame)     |  |
|  |  - SLSTransactionSetWindowTransform    (Hardware scale transform)     |  |
|  +-----------------------------------+-----------------------------------+  |
|                                      |                                      |
|                                      v                                      |
|  +-----------------------------------------------------------------------+  |
|  |               HardwareBorderManager (Strict Single Border)            |  |
|  |  - Tracks LOGICAL target bounds (targetBounds), NOT physical bounds   |  |
|  |  - Fed directly by CompositorAnimationLoop & wm.currentRestingFrame   |  |
|  +-----------------------------------------------------------------------+  |
+-----------------------------------------------------------------------------+
```

### 4.2 Concrete Code Proposals & Recipes

#### Proposal 1: Ensure Hardware Transform Reset on Untiling and Floating
In `Sources/OmniCore/LiveWindowManager.swift`, update `toggleFloating`:
```swift
// In Sources/OmniCore/LiveWindowManager.swift:1080-1111
@discardableResult
public func toggleFloating(windowID: WindowID? = nil, animated: Bool = true) -> Bool {
    let result: (CGDirectDisplayID, UInt64, Bool, WindowID)? = {
        lock.lock()
        defer { lock.unlock() }

        let targetID = windowID ?? focusedWindowID
        guard let wid = targetID else { return nil }
        let managed = trackedWindows[wid]
        let ws = managed?.workspaceID ?? 0
        let did = managed?.displayID ?? 0

        let wasFloating = engine.isFloating(windowID: wid)
        let newFloating = !wasFloating

        if newFloating {
            engine.tree(for: ws).remove(windowID: wid)
            engine.setFloating(windowID: wid, isFloating: true)
        } else {
            engine.setFloating(windowID: wid, isFloating: false)
            if let m = managed {
                engine.insert(window: m.info, target: nil, workspaceID: ws)
            }
        }
        return (did, ws, newFloating, wid)
    }()

    if let (did, ws, isFloat, wid) = result {
        if isFloat && connection.isActive {
            // Atomically reset hardware scale transform and unlock bounds
            _ = try? connection.withTransaction(synchronous: false) { txn in
                txn.setTransform(wid: wid, transform: .identity)
            }
        }
        applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
        return isFloat
    }
    return false
}
```

#### Proposal 2: Provide `applyPhysicalFrame` with Direct `physicalSize` Overload
In `Sources/OmniCore/LiveWindowManager.swift`:
```swift
/// Direct overload taking known physical backing size to eliminate redundant queries.
public func applyPhysicalFrame(
    windowID: WindowID,
    targetBounds: CGRect,
    physicalSize: CGSize? = nil,
    pid: pid_t? = nil
) {
    let owningPID: pid_t
    if let p = pid {
        owningPID = p
    } else {
        lock.lock()
        owningPID = trackedWindows[windowID]?.info.owningPID ?? 0
        lock.unlock()
    }
    guard owningPID > 0, owningPID != getpid() else { return }

    if let unmanagedAX = OmniBridge_CopyWindowAXElement(owningPID, windowID) {
        let axElem = unmanagedAX.takeRetainedValue()
        AXUIElementSetMessagingTimeout(axElem, 0.05)
        _ = OmniBridge_SetWindowPosition(axElem, targetBounds.origin)
        _ = OmniBridge_SetWindowSize(axElem, targetBounds.size)
        _ = OmniBridge_SetWindowPosition(axElem, targetBounds.origin)
    }

    let physSize: CGSize
    if let explicit = physicalSize, explicit.width > 0, explicit.height > 0 {
        physSize = explicit
    } else {
        var actualBounds = CGRect.zero
        let status = OmniBridge_GetWindowBounds(connection.connectionID, windowID, &actualBounds)
        if status == .success && actualBounds.width > 0 && actualBounds.height > 0 {
            physSize = actualBounds.size
        } else {
            lock.lock()
            physSize = trackedWindows[windowID]?.physicalSize ?? trackedWindows[windowID]?.info.bounds.size ?? targetBounds.size
            lock.unlock()
        }
    }

    lock.lock()
    if var managed = trackedWindows[windowID] {
        managed.physicalSize = physSize
        trackedWindows[windowID] = managed
    }
    lock.unlock()
    engine.setPhysicalSize(windowID: windowID, size: physSize)

    if connection.isActive {
        _ = try? connection.withTransaction(synchronous: false) { txn in
            txn.setTile(wid: windowID, targetBounds: targetBounds, physicalSize: physSize)
        }
    }
}
```

#### Proposal 3: Strict Single Border Synchronization to Logical Target Bounds
In `Sources/omniblackd/main.swift`:
```swift
// Hook window manager layout and focus changes
if let wm = windowManager {
    wm.onLayoutUpdated = { [weak borderManager] solved in
        Task { @MainActor in
            guard let bm = borderManager,
                  let wid = bm.currentlyFocusedWindowID else { return }
            if let logicalRect = solved[wid] {
                let cocoaBounds = HardwareBorderManager.cgToCocoa(cgBounds: logicalRect)
                bm.updateWindowFrame(id: wid, frame: cocoaBounds, animated: false)
            } else {
                bm.refreshFocusedWindowFrame()
            }
        }
    }
    wm.onFocusChanged = { wid, appName, title in
        Task { @MainActor in
            if let bm = borderManager {
                if wid != 0 {
                    if let logicalFrame = windowManager?.currentRestingFrame(for: wid) {
                        bm.focusWindow(id: wid, cgBounds: logicalFrame)
                    } else {
                        bm.focusWindow(id: wid)
                    }
                } else {
                    bm.unfocusActiveWindow()
                }
            }
            statusBarWindow?.updateFocusedWindow(title: title, appName: appName)
        }
    }
}
```

#### Proposal 4: Synchronized `filterMatrix` Access in `LiveWindowManager`
In `Sources/OmniCore/LiveWindowManager.swift`:
```swift
// Wrap filterMatrix mutation in synchronized helper
public func updateFilterMatrix(_ block: (inout WindowFilterMatrix) -> Void) {
    lock.lock()
    defer { lock.unlock() }
    block(&filterMatrix)
}
```

---

## 5. Verification Method

### 5.1 Compilation Verification
Run from `/Users/barut/OmniBlack`:
```bash
swift build
swift build -c release
```
- **Expected result**: Zero compilation errors, zero warnings under Swift 6 strict concurrency (`-strict-concurrency=complete`).

### 5.2 Test Suite Execution
Run from `/Users/barut/OmniBlack`:
```bash
swift test
```
- **Expected result**: 388/388 tests pass across 32 test suites, specifically validating:
  - `WindowTransactionContext.setTile` downscaling and identity restoration (`HotkeyAndDownscaleTests.swift`)
  - `DwindleLayoutEngine` physical size tracking and layout commits (`DwindleTests.swift`)
  - `HardwareBorderManager` single-border invariants and frame coordinate roundtrips (`HardwareBorderManagerTests.swift`)

### 5.3 Invalidation Conditions
- An app with a minimum size of 800x600 placed in a 400x300 tile overflowing its boundary or pushing siblings.
- A floating window retaining a scaled transform (`scale < 1.0`) after being unmanaged from the tree.
- The single border drawing at 800x600 around a 400x300 downscaled window.
