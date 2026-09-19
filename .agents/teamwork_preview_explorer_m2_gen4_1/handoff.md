# Handoff Report — Milestone M2: Strict Single-Border Enforcement (Zero Background Surfaces)

## 1. Observation

### 1.1 Source File Inventory & Physical Code Organization
- **`Sources/OmniUI/HardwareBorderManager.swift`**: Present (344 lines). Implements `HardwareBorderManager`.
- **`Sources/OmniUI/HardwareBorderWindow.swift`**: **Does not exist as an independent file**.
  - Direct observation: `find_by_name` for `*Border*` in `Sources/` returned only:
    1. `Sources/OmniUI/HardwareBorderManager.swift`
    2. `Sources/OmniUI/HardwareBorderView.swift`
  - `HardwareBorderWindow` is defined in `Sources/OmniUI/HardwareBorderView.swift` (lines 149–271):
    ```swift
    // MARK: - HardwareBorderWindow
    @MainActor
    public final class HardwareBorderWindow: NSWindow { ... }
    ```
  - It subclasses `NSWindow` with style mask `[.borderless]`, non-activating flags (`canBecomeKey = false`, `canBecomeMain = false`), level `.floatingWindow`, and collection behavior `[.canJoinAllSpaces, .stationary, .ignoresCycle]`.

### 1.2 Configuration & Enforcement of `singleBorderOnly`
- In `Sources/OmniUI/HardwareBorderManager.swift`:
  - Line 28:
    ```swift
    /// Strictly ONE border overlay exists in WindowServer exclusively for the active focused window.
    /// Unfocused background windows have strictly ZERO overlay surfaces, maximizing compositor performance.
    public let singleBorderOnly: Bool = true
    ```
  - Lines 55–74 (`init`):
    ```swift
    public init(
        connectionID: Int32 = WindowServerConnection.current.connectionID,
        cornerRadius: CGFloat = HardwareBorderView.defaultCornerRadius,
        rimWidth: CGFloat = HardwareBorderView.defaultRimWidth,
        focusedColor: CGColor = HardwareBorderView.defaultFocusedColor,
        unfocusedColor: CGColor = HardwareBorderView.defaultUnfocusedColor,
        singleBorderOnly: Bool = true,
        followSystemAXShowBorders: Bool = false
    ) {
        self.connectionID = connectionID
        self.cornerRadius = cornerRadius
        self.rimWidth = rimWidth
        self.focusedColor = focusedColor
        self.unfocusedColor = unfocusedColor
        self.followSystemAXShowBorders = followSystemAXShowBorders
        ...
    }
    ```
    `singleBorderOnly` is declared as an immutable constant `public let singleBorderOnly: Bool = true`. The initializer argument `singleBorderOnly: Bool = true` is ignored and cannot override the constant.
- Legacy multi-border dictionary removal:
  - In git commit `018b78f`, `HardwareBorderManager` had `public private(set) var managedBorders: [UInt32: HardwareBorderWindow] = [:]`.
  - In the current working tree, `managedBorders` has been completely deleted.
  - `setPersistentBorder(for:frame:isFocused:)` (lines 186–190):
    ```swift
    public func setPersistentBorder(for id: UInt32, frame: CGRect, isFocused: Bool = false) {
        if isFocused {
            focusWindow(id: id, frame: frame, animated: false)
        }
    }
    ```
    If `isFocused` is false, it does nothing; no border is created or retained for unfocused windows.
- In `Sources/omniblackd/main.swift`:
  - Line 27: `var singleBorderOnly: Bool = true`
  - Lines 87–88: `--multi-border` sets `config.singleBorderOnly = false`
  - Line 475: passes `singleBorderOnly: config.singleBorderOnly` to `HardwareBorderManager.init`
  - Line 481: `let modeStr = config.singleBorderOnly ? "single active window only (zero background overhead)" : "all windows (multi-border)"`
  Because `HardwareBorderManager.singleBorderOnly` is immutable `true`, passing `--multi-border` has no effect on `HardwareBorderManager`, but results in a misleading CLI log message.

### 1.3 Allocation, Management, and Movement Group Binding of `HardwareBorderWindow`
- Storage:
  - Line 43: `public private(set) var activeBorderWindow: HardwareBorderWindow?`
  - This is the sole window reference in `HardwareBorderManager`.
- Allocation & Reuse in `focusWindow(id:frame:animated:)` (lines 115–144):
  ```swift
  guard isEnabled, id > 0 else { return }

  let border: HardwareBorderWindow
  if let existing = activeBorderWindow {
      border = existing
  } else {
      let newBorder = HardwareBorderWindow(
          frame: frame,
          connectionID: connectionID,
          cornerRadius: cornerRadius,
          rimWidth: rimWidth,
          focusedColor: focusedColor,
          unfocusedColor: unfocusedColor
      )
      self.activeBorderWindow = newBorder
      border = newBorder
  }

  if currentlyFocusedWindowID == id {
      border.updateFrame(frame, animated: animated)
      border.setFocusState(.focused, animated: animated)
  } else {
      currentlyFocusedWindowID = id
      border.attach(to: id, frame: frame, focusState: .focused, animated: animated)
  }
  ```
- Attachment & Movement Group Locking in `HardwareBorderView.swift` (lines 209–236):
  ```swift
  public func attach(
      to targetWID: UInt32,
      frame: CGRect,
      focusState: BorderFocusState = .focused,
      animated: Bool = false
  ) {
      if isAttached && targetWindowID != targetWID {
          detach()
      }

      self.targetWindowID = targetWID
      self.setFrame(frame, display: true)
      self.borderView.frame = CGRect(origin: .zero, size: frame.size)
      self.borderView.updateFocusState(focusState, animated: animated)

      if targetWID > 0 {
          self.order(.above, relativeTo: Int(targetWID))
      } else {
          self.orderFront(nil)
      }

      let borderWID = UInt32(self.windowNumber)
      if connectionID > 0 && targetWID > 0 && borderWID > 0 {
          _ = OmniBridge_AddWindowToWindowMovementGroup(connectionID, targetWID, borderWID)
      }
  }
  ```
  Calls private SkyLight SPI `CGSAddWindowToWindowMovementGroup` via `OmniBridge_AddWindowToWindowMovementGroup`.

### 1.4 Single Window Invariant in WindowServer
- Only one instance of `HardwareBorderWindow` is instantiated across the entire daemon lifetime.
- On focus shifts, the same instance transfers from the old target to the new target.
- In `compositorLoop.onFrameCommitted` (`Sources/omniblackd/main.swift`, lines 677–685):
  ```swift
  compositorLoop.onFrameCommitted = { @Sendable frames in
      Task { @MainActor in
          guard let bm = borderManager else { return }
          for (wid, cgBounds) in frames {
              let cocoaBounds = HardwareBorderManager.cgToCocoa(cgBounds: cgBounds)
              bm.updateWindowFrame(id: wid, frame: cocoaBounds, animated: false)
          }
      }
  }
  ```
  `HardwareBorderManager.updateWindowFrame` checks `if currentlyFocusedWindowID == id`. All background windows are skipped with zero dictionary lookups and zero WindowServer transactions.

### 1.5 Focus Loss and Ordering Out
- Detachment logic in `HardwareBorderView.swift` (lines 239–251):
  ```swift
  public func detach() {
      guard isAttached else { return }

      let borderWID = UInt32(self.windowNumber)
      let oldTarget = targetWindowID
      self.targetWindowID = 0

      if connectionID > 0 && oldTarget > 0 && borderWID > 0 {
          _ = OmniBridge_RemoveWindowFromWindowMovementGroup(connectionID, oldTarget, borderWID)
      }

      self.orderOut(nil)
  }
  ```
  Calling `self.orderOut(nil)` removes the NSWindow from the WindowServer display tree (`isVisible == false`).
- Focus loss triggers in `HardwareBorderManager.swift`:
  1. `unfocusWindow(id: UInt32)` (lines 160–165):
     ```swift
     if currentlyFocusedWindowID == id {
         activeBorderWindow?.detach()
         currentlyFocusedWindowID = 0
     }
     ```
  2. `unfocusActiveWindow()` (lines 168–172): calls `unfocusWindow(id: currentlyFocusedWindowID)`.
  3. `removeBorder(for windowID: UInt32)` (lines 193–197): calls `unfocusWindow(id: windowID)`.
  4. `removeAllBorders()` (lines 200–207):
     ```swift
     if let active = activeBorderWindow {
         active.detach()
         active.close()
         activeBorderWindow = nil
     }
     currentlyFocusedWindowID = 0
     ```
  5. `handleAppActivated(targetPID:)` (lines 338–341):
     ```swift
     if !foundWindow {
         unfocusActiveWindow()
         onFocusChanged?(0, NSWorkspace.shared.frontmostApplication?.localizedName, nil)
     }
     ```
- Existing Gaps in Focus Loss Handling:
  1. `refreshFocusedWindowFrame()` (lines 175–183):
     ```swift
     let err = OmniBridge_GetWindowBounds(connectionID, currentlyFocusedWindowID, &cgBounds)
     if err == .success && cgBounds.width > 0 && cgBounds.height > 0 {
         let cocoaRect = Self.cgToCocoa(cgBounds: cgBounds)
         updateWindowFrame(id: currentlyFocusedWindowID, frame: cocoaRect, animated: false)
     }
     ```
     If `err != .success` (target window destroyed / minimized), it does not order out. It leaves the border lingering at its old coordinates.
  2. `focusWindow(id: UInt32, ...)` (line 116):
     `guard isEnabled, id > 0 else { return }`
     Passing `id == 0` is a no-op instead of triggering `unfocusActiveWindow()`.
  3. `handleAppActivated(targetPID:)` (line 316):
     `guard pid > 0 else { return }`
     When `pid <= 0` (e.g. frontmost application terminated), it returns early without calling `unfocusActiveWindow()`.
  4. `Sources/omniblackd/main.swift` (lines 694–699):
     ```swift
     wm.onFocusChanged = { wid, appName, title in
         Task { @MainActor in
             borderManager?.refreshFocusedWindowFrame()
             statusBarWindow?.updateFocusedWindow(title: title, appName: appName)
         }
     }
     ```
     When `LiveWindowManager` changes focus internally (via hotkeys or tiling), calling `refreshFocusedWindowFrame()` queries the OLD `currentlyFocusedWindowID`. It does not switch focus to `wid` if `wid > 0`, nor does it order out if `wid == 0`.
  5. Dynamic property updates:
     `rimWidth`, `cornerRadius`, `focusedColor`, and `unfocusedColor` on `HardwareBorderManager` (lines 21–24) are stored properties lacking `didSet` observers. Direct mutations (from config reload or IPC socket) do not propagate to `activeBorderWindow?.borderView`.

---

## 2. Logic Chain

1. **Premise**: Milestone M2 requires strict single-border enforcement (`singleBorderOnly = true`), complete elimination of multi-border tracking dictionaries, exactly one `HardwareBorderWindow` in WindowServer, and guaranteed order-out when focus is lost.
2. **Evidence for Configuration (Section 1.2)**: `HardwareBorderManager` declares `public let singleBorderOnly: Bool = true`. The legacy dictionary `managedBorders` has already been removed from `HardwareBorderManager.swift`. All methods now operate on a single `activeBorderWindow`.
3. **Evidence for Lifecycle & Allocation (Section 1.3 & 1.4)**: `focusWindow` lazily allocates `activeBorderWindow` once on first focus and reuses it for all subsequent focus transitions. Switching focus from window A to window B detaches from A, unlinks movement groups, updates coordinates to B, re-links movement groups to B, and orders the window `.above` B. At no point are two border windows created or active simultaneously.
4. **Evidence for Focus Loss Semantics (Section 1.5)**: Calling `detach()` executes `self.orderOut(nil)`. This immediately removes the border window from WindowServer composition.
5. **Deduction of Remaining Deficiencies**:
   - Because `refreshFocusedWindowFrame()` does not handle error returns from `OmniBridge_GetWindowBounds`, a destroyed or minimized window can leave a orphaned border on screen until another window is focused.
   - Because `handleAppActivated` returns early if `pid <= 0`, dismissing all applications leaves the border visible.
   - Because `focusWindow(id: 0, ...)` does nothing, callers passing 0 on focus loss fail to order out the border.
   - Because `omniblackd/main.swift` does not bridge `wm.onFocusChanged` to `focusWindow(id: cgBounds:)` / `unfocusActiveWindow()`, internal tiling focus shifts do not cleanly retarget or dismiss the border.
   - Because styling properties lack `didSet`, config hot-reloading does not dynamically update the visible border.

---

## 3. Caveats

1. **File Naming**: The dispatch referred to `Sources/OmniUI/HardwareBorderWindow.swift`. The type `HardwareBorderWindow` actually resides in `Sources/OmniUI/HardwareBorderView.swift`. It is structurally sound and compiles cleanly, but keeping both in one file vs splitting into `HardwareBorderWindow.swift` is an architectural choice. If split into `Sources/OmniUI/HardwareBorderWindow.swift`, `Package.swift` requires no change since all files in `Sources/OmniUI/` compile into target `OmniUI`.
2. **AXShowBorders System Monitoring**: `syncWithSystemAXBorders()` only enables borders when macOS Accessibility "Show Borders" is activated; it does not disable them when deactivated (which preserves the user's manual preference).
3. **Multi-Display Screen Coordinates**: Coordinate conversion `cgToCocoa` and `cocoaToCG` uses `NSScreen.screens.first?.frame.height`. For multi-display setups, WindowServer and Cocoa coordinate flips are display-relative, which `LiveWindowManager` and `SpaceManager` coordinate during layout passes.

---

## 4. Conclusion

The core single-border architecture is already solidly designed:
- `singleBorderOnly = true` is enforced as an immutable constant.
- Legacy `managedBorders` dictionary is eliminated from `HardwareBorderManager.swift`.
- Exactly one `HardwareBorderWindow` is allocated and reused.
- `detach()` orders out the window via `orderOut(nil)`.

To achieve 100% airtight robustness for Milestone M2, the following concrete changes are recommended:

### Proposed Changes

#### 1. In `Sources/OmniUI/HardwareBorderManager.swift`:
```swift
// A. Property observers for dynamic styling updates:
public var cornerRadius: CGFloat {
    didSet {
        let clamped = max(0.0, cornerRadius)
        activeBorderWindow?.borderView.cornerRadius = clamped
    }
}
public var rimWidth: CGFloat {
    didSet {
        let clamped = max(0.5, rimWidth)
        activeBorderWindow?.borderView.rimWidth = clamped
    }
}
public var focusedColor: CGColor {
    didSet {
        activeBorderWindow?.borderView.focusedColor = focusedColor
    }
}
public var unfocusedColor: CGColor {
    didSet {
        activeBorderWindow?.borderView.unfocusedColor = unfocusedColor
    }
}

// B. In focusWindow(id:frame:animated:):
public func focusWindow(id: UInt32, frame: CGRect, animated: Bool = true) {
    guard isEnabled else { return }
    if id == 0 {
        unfocusActiveWindow()
        return
    }
    // (rest of existing focusWindow implementation)
}

// C. In refreshFocusedWindowFrame():
public func refreshFocusedWindowFrame() {
    guard isEnabled, currentlyFocusedWindowID > 0 else { return }
    var cgBounds = CGRect.zero
    let err = OmniBridge_GetWindowBounds(connectionID, currentlyFocusedWindowID, &cgBounds)
    if err == .success && cgBounds.width > 0 && cgBounds.height > 0 {
        let cocoaRect = Self.cgToCocoa(cgBounds: cgBounds)
        updateWindowFrame(id: currentlyFocusedWindowID, frame: cocoaRect, animated: false)
    } else {
        // Window is invalid, closed, or minimized: order out immediately
        unfocusActiveWindow()
    }
}

// D. In handleAppActivated(targetPID:):
private func handleAppActivated(targetPID: pid_t?) {
    guard isEnabled else { return }
    let pid = targetPID ?? NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
    guard pid > 0 else {
        unfocusActiveWindow()
        onFocusChanged?(0, nil, nil)
        return
    }
    // (rest of existing handleAppActivated implementation)
}
```

#### 2. In `Sources/omniblackd/main.swift`:
- Wire `wm.onFocusChanged` to properly update `HardwareBorderManager`:
```swift
wm.onFocusChanged = { wid, appName, title in
    Task { @MainActor in
        if wid > 0 {
            var cgBounds = CGRect.zero
            if OmniBridge_GetWindowBounds(connection.connectionID, wid, &cgBounds) == .success && cgBounds.width > 0 && cgBounds.height > 0 {
                borderManager?.focusWindow(id: wid, cgBounds: cgBounds, animated: false)
            } else {
                borderManager?.refreshFocusedWindowFrame()
            }
        } else {
            borderManager?.unfocusActiveWindow()
        }
        statusBarWindow?.updateFocusedWindow(title: title, appName: appName)
    }
}
```
- Deprecate / remove `--multi-border` from `CLIConfig` to avoid confusing users, since multi-border is obsolete and single-border is strictly enforced.

#### 3. New Unit Tests in `Tests/OmniCoreTests/Phase4Tests.swift`:
Add tests specifically verifying:
1. `orderOut` on focus loss (`isVisible == false` after `unfocusActiveWindow()`, `unfocusWindow()`, and `removeBorder()`).
2. `focusWindow(id: 0, ...)` orders out the border window.
3. Target identity reuse across 50 simulated focus changes (verifying `ObjectIdentifier(activeBorderWindow!)` never changes).
4. `refreshFocusedWindowFrame()` orders out when target window bounds cannot be retrieved.
5. Dynamic property updates immediately reflect on `activeBorderWindow?.borderView`.

---

## 5. Verification Method

### 5.1 Test Commands
1. Run Phase 4 border tests:
   ```bash
   swift test --filter Phase4Tests
   ```
2. Run full test suite across all modules:
   ```bash
   swift test
   ```
3. Run release build to guarantee zero compiler warnings:
   ```bash
   swift build -c release
   ```

### 5.2 Files to Inspect
- `Sources/OmniUI/HardwareBorderManager.swift`: verify `singleBorderOnly = true`, property observers, and order-out paths.
- `Sources/OmniUI/HardwareBorderView.swift`: verify `detach()` orders out (`orderOut(nil)`) and unlinks movement group.
- `Sources/omniblackd/main.swift`: verify `wm.onFocusChanged` integration and elimination of `--multi-border`.
- `Tests/OmniCoreTests/Phase4Tests.swift`: verify single-border invariant and focus loss test cases.

### 5.3 Invalidation Conditions
- Any introduction of `[UInt32: HardwareBorderWindow]` or arrays of border windows invalidates single-border enforcement.
- Any creation of a border window for an unfocused window invalidates the zero background surfaces requirement.
- Any failure of `detach()` or `unfocusActiveWindow()` to call `orderOut(nil)` invalidates focus loss handling.
