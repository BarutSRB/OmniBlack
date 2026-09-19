# Handoff Report — Milestone M2: Strict Single-Border Enforcement & Legacy Removal Audit

## 1. Observation

Direct source-code audit across `Sources/` and `Tests/` yields the following verified observations:

### Observation 1.1: Removal of Legacy Multi-Border Dictionary `managedBorders`
- **Location**: `Sources/OmniUI/HardwareBorderManager.swift` (formerly lines 45–48 in git commit `018b78f`)
- **Git History**: Commit `018b78f` previously declared:
  ```swift
  /// Optional dictionary of borders maintained when tracking multiple windows simultaneously (legacy/multi-border mode).
  public private(set) var managedBorders: [UInt32: HardwareBorderWindow] = [:]
  ```
- **Current Working Tree**: In the working directory diff (`git diff Sources/OmniUI/HardwareBorderManager.swift`), `managedBorders` has been completely deleted.
- **Exhaustive Codebase Search**:
  - Grep query `[UInt32: HardwareBorderWindow]` and `[WindowID: HardwareBorderWindow]` across `Sources/` returns 0 results.
  - Exactly one border window reference exists on the manager:
    ```swift
    // HardwareBorderManager.swift:43
    public private(set) var activeBorderWindow: HardwareBorderWindow?
    ```

### Observation 1.2: Vestigial Method `setPersistentBorder`
- **Location**: `Sources/OmniUI/HardwareBorderManager.swift:186–190`
- **Content**:
  ```swift
  /// Explicitly focuses or updates the border for the designated window ID.
  public func setPersistentBorder(for id: UInt32, frame: CGRect, isFocused: Bool = false) {
      if isFocused {
          focusWindow(id: id, frame: frame, animated: false)
      }
  }
  ```
- **Caller Check**: Grep search across `Sources/` and `Tests/` confirms 0 callers exist for `setPersistentBorder`. The Phase 4 unit tests (`Tests/OmniCoreTests/Phase4Tests.swift:155–180`) were migrated to `focusWindow(id:frame:animated:)`. If called with `isFocused: false`, it performs a silent no-op.

### Observation 1.3: Dead `--multi-border` CLI Option and Config Field in `omniblackd`
- **Location**: `Sources/omniblackd/main.swift`
  - Line 27: `var singleBorderOnly: Bool = true` in `CLIConfig`
  - Lines 87–88:
    ```swift
    case "--multi-border":
        config.singleBorderOnly = false
    ```
  - Line 159 (`printUsage`):
    ```swift
    --multi-border           Enable borders on all windows simultaneously (legacy multi-border mode).
    ```
  - Line 475: `singleBorderOnly: config.singleBorderOnly,` passed to `HardwareBorderManager.init`
  - Lines 481–482:
    ```swift
    let modeStr = config.singleBorderOnly ? "single active window only (zero background overhead)" : "all windows (multi-border)"
    print("[+] Hardware borders active: width=\(initialWidth)pt, radius=\(initialRadius)pt, mode=\(modeStr).")
    ```
- **Mismatch**: In `HardwareBorderManager.swift:28`, `public let singleBorderOnly: Bool = true` is an immutable constant. Passing `singleBorderOnly: false` to `HardwareBorderManager.init` does nothing. Claiming `--multi-border` in `main.swift` is false documentation and dead legacy code.

### Observation 1.4: Focus Loss Handling in `HardwareBorderManager`
- **Location**: `Sources/OmniUI/HardwareBorderManager.swift:313–316`
- **Content**:
  ```swift
  private func handleAppActivated(targetPID: pid_t?) {
      guard isEnabled else { return }
      let pid = targetPID ?? NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
      guard pid > 0 else { return }
  ...
  ```
- **Flaw**: If macOS frontmost application is nil (e.g. desktop clicked, lock screen, switching spaces to empty space, `pid <= 0`), the function exits on `guard pid > 0 else { return }` without calling `unfocusActiveWindow()`. As a result, the border window remains visible over the old target window or previous space instead of being ordered out.

### Observation 1.5: Focus Change Hook in `main.swift`
- **Location**: `Sources/omniblackd/main.swift:694–699`
- **Content**:
  ```swift
  wm.onFocusChanged = { wid, appName, title in
      Task { @MainActor in
          borderManager?.refreshFocusedWindowFrame()
          statusBarWindow?.updateFocusedWindow(title: title, appName: appName)
      }
  }
  ```
- **Flaw**: When `LiveWindowManager` shifts focus to a new window (`wid > 0`), calling `refreshFocusedWindowFrame()` queries WindowServer bounds for `currentlyFocusedWindowID` (which is still the *previous* window ID). `borderManager` is never informed of the new `wid`. When focus is lost (`wid == 0`), `refreshFocusedWindowFrame()` does nothing because `guard isEnabled, currentlyFocusedWindowID > 0 else { return }`.

### Observation 1.6: Window Destruction in `LiveWindowManager`
- **Location**: `Sources/OmniCore/LiveWindowManager.swift:765–767`
- **Content**:
  ```swift
  if focusedWindowID == wid {
      focusedWindowID = nil
  }
  ```
- **Flaw**: When the currently focused window is destroyed (`handleWindowDestroyed`), `focusedWindowID` is set to `nil`, but `onFocusChanged?(0, nil, nil)` is never fired, leaving the border attached until another app activation event occurs.

### Observation 1.7: Unfocused Styling in `HardwareBorderView`
- **Location**: `Sources/OmniUI/HardwareBorderView.swift:12–13, 105–107`
- **Content**: `BorderFocusState.unfocused` exists in `HardwareBorderView` and sets `targetColor = unfocusedColor; targetOpacity = 0.75`. In single-border mode, background windows never have a 0.75-opacity border; they have strictly zero surfaces. When unfocused, `HardwareBorderWindow.detach()` calls `orderOut(nil)`.

---

## 2. Logic Chain

1. **Step 1 (Zero Background Overlays Guarantee)**:
   - Supported by **Observation 1.1**: The deletion of `managedBorders: [UInt32: HardwareBorderWindow]` ensures that `HardwareBorderManager` possesses only a single instance variable `activeBorderWindow: HardwareBorderWindow?`.
   - Supported by `HardwareBorderManager.swift:120–133`: `activeBorderWindow` is lazily created once and reused. When switching windows, `HardwareBorderWindow.attach(to:frame:focusState:animated:)` explicitly detaches from the old window (`detach()` -> `OmniBridge_RemoveWindowFromWindowMovementGroup` + `self.orderOut(nil)`), binds to the new window, and re-adds to the new window's movement group.
   - Therefore, at no point can more than one `HardwareBorderWindow` exist in WindowServer.

2. **Step 2 (Removal of Dead Multi-Border Paths)**:
   - Supported by **Observation 1.2**: `setPersistentBorder` was an entrypoint for storing background borders in `managedBorders`. With `managedBorders` gone, `setPersistentBorder` is a vestigial wrapper that only calls `focusWindow` if `isFocused == true` and does nothing if `isFocused == false`. Removing `setPersistentBorder` cleans the API surface and eliminates any ambiguity about persistent background borders.
   - Supported by **Observation 1.3**: `--multi-border` in `omniblackd/main.swift` gives the false impression that a multi-border mode is supported. Because `HardwareBorderManager.singleBorderOnly` is an immutable `let`, `--multi-border` does nothing in the engine. Removing the CLI argument, the `singleBorderOnly` variable in `CLIConfig`, and the help text aligns the daemon CLI with the strict single-border architectural invariant (R2).

3. **Step 3 (Elimination of Lingering Border Surfaces on Focus Loss)**:
   - Supported by **Observation 1.4**: In `HardwareBorderManager.handleAppActivated`, handling `pid <= 0` by executing `unfocusActiveWindow()` ensures that whenever focus shifts to the desktop or away from any valid window, the single border window is immediately detached and ordered out (`orderOut(nil)`).
   - Supported by **Observation 1.5**: In `omniblackd/main.swift:694–699`, updating `wm.onFocusChanged` to check `wid`:
     - If `wid == 0`: call `borderManager?.unfocusActiveWindow()`.
     - If `wid > 0`: call `borderManager?.focusWindow(id: wid, ...)` (querying bounds via `wm` or `OmniBridge_GetWindowBounds`). This ensures internal window manager focus switches (such as directional navigation, tab selection, or hotkey cycling) immediately transfer the single border to the newly focused window.
   - Supported by **Observation 1.6**: In `LiveWindowManager.handleWindowDestroyed`, invoking `onFocusChanged?(0, nil, nil)` when `focusedWindowID == wid` guarantees that closing or destroying the active window immediately triggers `unfocusActiveWindow()`.

4. **Step 4 (Compositor Loop Efficiency)**:
   - Supported by `Sources/omniblackd/main.swift:677–685`: The compositor commit callback currently iterates over all `frames` in `compositorLoop.onFrameCommitted`. Changing this to directly lookup `frames[bm.currentlyFocusedWindowID]` avoids unnecessary coordinate transformations on background windows that have no border surface.

---

## 3. Caveats

1. **System AXShowBorders Integration**: `HardwareBorderManager` includes `followSystemAXShowBorders` (tracking `com.apple.universalaccess AXShowBorders`). When system AX borders are active, OmniBlack keeps its single border enabled; it does not fall back to multi-window borders because macOS itself renders native window outlines when AXShowBorders is enabled.
2. **`BorderFocusState.unfocused` in `HardwareBorderView`**: `HardwareBorderView` retains the `.unfocused` enum case for standalone component rendering and unit tests (`Phase4Tests.swift:50–68`). In `HardwareBorderManager`, `.unfocused` is never applied to background windows because background windows have zero overlay surfaces.

---

## 4. Conclusion

The audit verifies that the core multi-border dictionary (`managedBorders`) has already been excised from `HardwareBorderManager.swift`. To achieve complete, airtight compliance with Milestone M2 (R2: Strict Single-Border Enforcement & Zero Background Surfaces), the following targeted changes are recommended:

### Recommended Code Actions:

1. **In `Sources/OmniUI/HardwareBorderManager.swift`**:
   - **Remove** `setPersistentBorder(for:frame:isFocused:)` (lines 186–190).
   - **Fix** `handleAppActivated(targetPID:)` (lines 315–317) to order out when `pid <= 0`:
     ```swift
     guard pid > 0 else {
         unfocusActiveWindow()
         onFocusChanged?(0, nil, nil)
         return
     }
     ```
   - **Add convenience** `focusWindow(id: UInt32, animated: Bool = true)` that queries live WindowServer bounds via `OmniBridge_GetWindowBounds` so callers with just a `WindowID` can easily transfer focus.

2. **In `Sources/omniblackd/main.swift`**:
   - **Remove** `var singleBorderOnly: Bool = true` from `CLIConfig` (line 27).
   - **Remove** `case "--multi-border":` from `parseArguments()` (lines 87–88).
   - **Remove** `--multi-border` line from `printUsage()` (line 159).
   - **Simplify** `HardwareBorderManager` initialization (lines 475, 481–482) to remove `singleBorderOnly: config.singleBorderOnly` and log strict single-border mode.
   - **Wire** `wm.onFocusChanged` (lines 694–699) to transfer or clear focus:
     ```swift
     wm.onFocusChanged = { wid, appName, title in
         Task { @MainActor in
             if wid == 0 {
                 borderManager?.unfocusActiveWindow()
             } else {
                 var cgBounds = CGRect.zero
                 if OmniBridge_GetWindowBounds(connection.connectionID, wid, &cgBounds) == .success,
                    cgBounds.width > 0 && cgBounds.height > 0 {
                     let cocoaBounds = HardwareBorderManager.cgToCocoa(cgBounds: cgBounds)
                     borderManager?.focusWindow(id: wid, frame: cocoaBounds, animated: true)
                 }
             }
             statusBarWindow?.updateFocusedWindow(title: title, appName: appName)
         }
     }
     ```
   - **Optimize** `compositorLoop.onFrameCommitted` (lines 677–685) to query `frames[bm.currentlyFocusedWindowID]` directly.

3. **In `Sources/OmniCore/LiveWindowManager.swift`**:
   - **In `handleWindowDestroyed`** (line 765–767), fire `onFocusChanged?(0, nil, nil)` when `focusedWindowID == wid`.

---

## 5. Verification Method

To independently verify these findings and confirm zero background surfaces and test integrity:

1. **Run Unit & Integration Tests**:
   ```bash
   swift test --filter Phase4Tests
   swift test
   ```
   *Expected result*: All 21 tests in `Phase4Tests` pass, including `testHardwareBorderManagerStrictSingleBorderGuarantee` and `testHardwareBorderManagerSingleBorderInvariant`. All 290 tests across 23 suites pass.

2. **Grep Codebase for Multi-Border Dictionaries**:
   ```bash
   git grep -n "managedBorders"
   git grep -n "setPersistentBorder"
   git grep -n "multi-border"
   ```
   *Expected result*: Confirms all residual references and dead paths.

3. **Release Compilation Check**:
   ```bash
   swift build -c release
   ```
   *Expected result*: Builds cleanly with 0 errors under Swift 6 strict concurrency.
