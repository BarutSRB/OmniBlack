# Handoff Report: Milestone M2 — Strict Single-Border Enforcement Test Coverage & Verification

## 1. Observation

### 1.1 Existing Test Suite Baseline
- Executed `swift test`:
  ```
  ✔ Test run with 290 tests in 23 suites passed after 2.859 seconds.
  ```
  All 290 unit and integration tests compile and pass under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) with zero warnings and zero errors.

### 1.2 Inventory of Existing Border Tests
Search across `Tests/` located border-related tests exclusively in `Tests/OmniCoreTests/Phase4Tests.swift` and `Tests/OmniCoreTests/OmniCoreTests.swift`:
1. `Tests/OmniCoreTests/OmniCoreTests.swift:89-93`:
   - `testHardwareBorderLayerRuntime`: Verifies `omniwm_layer_border_available() == true`.
2. `Tests/OmniCoreTests/Phase4Tests.swift:16-47`:
   - `testHardwareBorderViewLayerProperties`: Asserts backing `CALayer` configuration, masksToBounds, rim properties, and corner radii.
3. `Tests/OmniCoreTests/Phase4Tests.swift:49-76`:
   - `testHardwareBorderViewFocusTransitions`: Tests visual state updates for `.focused`, `.unfocused`, and `.custom(color, opacity)`.
4. `Tests/OmniCoreTests/Phase4Tests.swift:78-96`:
   - `testHardwareBorderWindowAttributes`: Tests `HardwareBorderWindow` NSWindow attributes (`isOpaque == false`, `hasShadow == false`, `ignoresMouseEvents == true`, `canBecomeKey == false`, `level == .floatingWindow`, `collectionBehavior`).
5. `Tests/OmniCoreTests/Phase4Tests.swift:98-121`:
   - `testHardwareBorderWindowAttachDetach`: Tests `window.attach(to: 1001, ...)`, `updateFrame(...)`, and `detach()`.
6. `Tests/OmniCoreTests/Phase4Tests.swift:125-153`:
   - `testHardwareBorderManagerFocusSwitching`: Focuses window 501, switches to 502, calls `unfocusWindow(id: 502)`.
7. `Tests/OmniCoreTests/Phase4Tests.swift:155-180`:
   - `testHardwareBorderManagerStrictSingleBorderGuarantee`: Focuses 101, switches to 102, calls `unfocusWindow(id: 102)`, and `removeAllBorders()`.
8. `Tests/OmniCoreTests/Phase4Tests.swift:182-206`:
   - `testHardwareBorderManagerSingleBorderInvariant`: Verifies `manager.singleBorderOnly == true`, focuses 201, switches to 202.
9. `Tests/OmniCoreTests/Phase4Tests.swift:208-239`:
   - `testHardwareBorderThemingAndHexParsing`: Validates hex color parsing, rim width clamping, corner radius clamping.
10. `Tests/OmniCoreTests/Phase4Tests.swift:241-256`:
    - `testHardwareBorderSystemAXIntegration`: Validates `isSystemAXShowBordersEnabled` and `followSystemAXShowBorders`.
11. `Tests/OmniCoreTests/Phase4Tests.swift:472-487`:
    - `testHardwareBorderManagerCoordinateConversion`: CoreGraphics to Cocoa coordinate roundtrip.
12. `Tests/OmniCoreTests/Phase4Tests.swift:489-519`:
    - `testHardwareBorderManagerConvenienceAndUnfocus`: Validates `focusWindow(id:cgBounds:)`, `onFocusChanged` callback, `refreshFocusedWindowFrame()`, and `unfocusActiveWindow()`.

### 1.3 Implementation Analysis: `HardwareBorderManager.swift` & `HardwareBorderView.swift`
- In `Sources/OmniUI/HardwareBorderManager.swift`:
  - Line 28:
    ```swift
    public let singleBorderOnly: Bool = true
    ```
    The single border invariant is declared as an immutable constant.
  - Line 43:
    ```swift
    public private(set) var activeBorderWindow: HardwareBorderWindow?
    ```
    Exactly one optional `HardwareBorderWindow` reference exists. There are zero multi-window collections (no `[UInt32: HardwareBorderWindow]` dictionaries or arrays).
  - Lines 115-144 (`focusWindow`):
    ```swift
    public func focusWindow(id: UInt32, frame: CGRect, animated: Bool = true) {
        guard isEnabled, id > 0 else { return }

        let border: HardwareBorderWindow
        if let existing = activeBorderWindow {
            border = existing
        } else {
            let newBorder = HardwareBorderWindow(...)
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
    }
    ```
    The manager lazily instantiates `activeBorderWindow` upon first focus and reuses the exact same window instance across all subsequent window focus switches.
  - Lines 160-172 (`unfocusWindow` / `unfocusActiveWindow`):
    ```swift
    public func unfocusWindow(id: UInt32) {
        if currentlyFocusedWindowID == id {
            activeBorderWindow?.detach()
            currentlyFocusedWindowID = 0
        }
    }
    public func unfocusActiveWindow() {
        if currentlyFocusedWindowID > 0 {
            unfocusWindow(id: currentlyFocusedWindowID)
        }
    }
    ```
  - Lines 239-251 of `HardwareBorderView.swift` (`detach`):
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
    `detach()` removes the WindowServer movement group pairing via `OmniBridge_RemoveWindowFromWindowMovementGroup` and explicitly invokes `orderOut(nil)`.
  - Lines 215-217 of `HardwareBorderView.swift` (`attach`):
    ```swift
    if isAttached && targetWindowID != targetWID {
        detach()
    }
    ```
    When switching from window A to window B, `attach` automatically calls `detach()` first, ensuring window A is unlinked from the movement group and ordered out before attaching to window B.
  - Lines 186-190 of `HardwareBorderManager.swift` (`setPersistentBorder`):
    ```swift
    public func setPersistentBorder(for id: UInt32, frame: CGRect, isFocused: Bool = false) {
        if isFocused {
            focusWindow(id: id, frame: frame, animated: false)
        }
    }
    ```
    Non-focused calls (`isFocused == false`) are already no-ops, but the method name is a vestigial artifact.
  - Lines 87-88 and 481 in `Sources/omniblackd/main.swift`:
    ```swift
    case "--multi-border":
        config.singleBorderOnly = false
    ```
    and
    ```swift
    let modeStr = config.singleBorderOnly ? "single active window only (zero background overhead)" : "all windows (multi-border)"
    ```
    `--multi-border` remains in `main.swift` CLI parsing even though `HardwareBorderManager` has no multi-border capability.

---

## 2. Logic Chain

### 2.1 Critical Test Coverage Gaps Identified
While `Phase4Tests.swift` contains high-level focus-switching checks, significant verification gaps remain regarding strict single-border enforcement and zero background surfaces:

1. **Object Identity Invariant (`===`) Not Asserted**:
   - Existing tests (`testHardwareBorderManagerFocusSwitching`, `testHardwareBorderManagerStrictSingleBorderGuarantee`, `testHardwareBorderManagerSingleBorderInvariant`) check `currentlyFocusedWindowID` and `targetWindowID`, but NEVER assert `manager.activeBorderWindow === previousBorderWindow`.
   - Without asserting reference identity, a regression that creates a new window on each focus switch (leaking WindowServer resources) would pass existing tests undetected.

2. **WindowServer `orderOut` Visibility Never Directly Asserted**:
   - Existing tests only verify `isAttached == false`.
   - In AppKit, `detach()` calls `self.orderOut(nil)`. The test suite never asserts `#expect(manager.activeBorderWindow?.isVisible == false)`, meaning an implementation that fails to call `orderOut(nil)` or leaves the window visible on screen would pass unnoticed.

3. **Missing Focus Loss Handling for `nil` or 0 Window ID**:
   - `HardwareBorderManager.focusWindow(id: UInt32, ...)` has `guard isEnabled, id > 0 else { return }`.
   - If focus shifts to the desktop or an unmanaged surface and the caller invokes `focusWindow(id: 0, ...)` or passes `nil`, `focusWindow` currently exits early without unfocusing the previous window.
   - There is no API overload `focusWindow(id: UInt32?)` that accepts optional `nil` to automatically trigger `unfocusActiveWindow()`.

4. **Failure of `refreshFocusedWindowFrame()` on Window Destruction**:
   - In `refreshFocusedWindowFrame()`, if `OmniBridge_GetWindowBounds` fails because the window was destroyed, the function currently exits without calling `unfocusActiveWindow()`. This leaves an orphaned border window on screen.

5. **Tabbed Container Inactive Tab Surface Verification**:
   - In a tabbed container with 3 tabs (e.g. windows 301, 302, 303), only the active tab should be tracked. Existing tests in `TabContainerTests.swift` test tree structure, but zero tests assert that `HardwareBorderManager` creates zero border surfaces for inactive tabs (302, 303).

6. **Movement Group Clean Handoff Verification**:
   - Existing tests don't verify that Window A's movement group is cleanly disengaged and no frame updates for A affect the active border once focus has shifted to B.

---

## 3. Caveats
- `HardwareBorderWindow` and `HardwareBorderManager` depend on macOS AppKit and the SkyLight WindowServer connection. In headless CI environments without a display server, certain WindowServer calls return `kCGErrorNotImplemented` or `kCGErrorSuccess` mocks from `OmniBridge`. However, on macOS execution environments (like the current system), real AppKit window creation and `OmniBridge` calls operate successfully.
- Tests creating NSWindows should always run on `@MainActor` with `.serialized` execution to avoid WindowServer event queue contention and frame animation races.

---

## 4. Conclusion
1. The core single-border invariant is architecturally enforced in `HardwareBorderManager` via `public let singleBorderOnly: Bool = true` and `private(set) var activeBorderWindow: HardwareBorderWindow?`.
2. To achieve 100% test coverage and satisfy Milestone M2 requirements, a dedicated test suite `SingleBorderEnforcementTests.swift` must be introduced in `Tests/OmniCoreTests/`.
3. The test suite must rigorously verify:
   - Exactly one border window exists throughout arbitrary focus churn (asserting `===` identity).
   - Window A is cleanly detached (frame updates for A ignored, movement group unlinked) when focus moves to B.
   - Focus loss (`nil`, 0, or explicit unfocus) calls `orderOut(nil)` and asserts `isVisible == false`.
   - Tabbed containers guarantee zero background surfaces for inactive tabs.
   - Disabling or tearing down the manager destroys the border window with zero leaks.
4. Two small engineering enhancements are recommended for `HardwareBorderManager`:
   - Add `focusWindow(id: UInt32?, frame: CGRect = .zero)` where `nil` or `0` calls `unfocusActiveWindow()`.
   - In `refreshFocusedWindowFrame()`, if `OmniBridge_GetWindowBounds` returns an error, call `unfocusActiveWindow()`.

---

## 5. Verification Method & Designed Test Suite

### 5.1 Test Suite Specification: `SingleBorderEnforcementTests.swift`

Below is the complete, self-contained test implementation designed for `Tests/OmniCoreTests/SingleBorderEnforcementTests.swift`:

```swift
import Testing
import AppKit
import QuartzCore
import CoreGraphics
import Foundation
import OmniBridge
import OmniCore
import OmniUI

@Suite("OmniCore Milestone M2: Strict Single-Border Enforcement & Zero Background Surfaces", .serialized)
@MainActor
struct SingleBorderEnforcementTests {

    // MARK: - 1. Single Border Window Identity & Singleton Invariant

    @Test("Single Border: Exactly ONE border window is maintained across arbitrary focus shifts")
    func testSingleBorderWindowIdentityAndSingletonInvariant() {
        let manager = HardwareBorderManager(
            connectionID: WindowServerConnection.current.connectionID,
            singleBorderOnly: true
        )
        #expect(manager.singleBorderOnly == true)
        #expect(manager.activeBorderWindow == nil)
        #expect(manager.currentlyFocusedWindowID == 0)

        let frameA = CGRect(x: 100, y: 100, width: 500, height: 400)
        manager.focusWindow(id: 101, frame: frameA, animated: false)

        guard let initialBorderWindow = manager.activeBorderWindow else {
            #expect(Bool(false), "Active border window must be instantiated on first focus")
            return
        }
        #expect(initialBorderWindow.targetWindowID == 101)
        #expect(initialBorderWindow.isAttached == true)
        #expect(initialBorderWindow.isVisible == true)

        // Focus 102: Must reuse the exact same HardwareBorderWindow instance
        let frameB = CGRect(x: 650, y: 100, width: 500, height: 400)
        manager.focusWindow(id: 102, frame: frameB, animated: false)
        #expect(manager.activeBorderWindow === initialBorderWindow, "Border window instance must be reused (zero second window allocated)")
        #expect(manager.currentlyFocusedWindowID == 102)
        #expect(initialBorderWindow.targetWindowID == 102)

        // Focus churn across 50 sequential window focus switches
        for wid in 200...250 {
            let churnFrame = CGRect(x: CGFloat(wid * 2), y: 100, width: 400, height: 300)
            manager.focusWindow(id: UInt32(wid), frame: churnFrame, animated: false)
            #expect(manager.activeBorderWindow === initialBorderWindow, "Border window identity must remain constant across all focus transitions")
            #expect(manager.currentlyFocusedWindowID == UInt32(wid))
            #expect(initialBorderWindow.targetWindowID == UInt32(wid))
            #expect(initialBorderWindow.frame == churnFrame)
        }

        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
        #expect(manager.currentlyFocusedWindowID == 0)
    }

    // MARK: - 2. Clean Focus Handoff & Zero Residual Overlay on Window A

    @Test("Single Border: Switching from Window A to Window B leaves zero overlay on Window A")
    func testFocusSwitchCleanHandoffAndZeroOverlayOnPreviousWindow() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)

        let frameA = CGRect(x: 50, y: 50, width: 400, height: 300)
        let frameB = CGRect(x: 500, y: 150, width: 700, height: 500)

        // 1. Focus Window A
        manager.focusWindow(id: 501, frame: frameA, animated: false)
        guard let border = manager.activeBorderWindow else {
            #expect(Bool(false), "Border must exist")
            return
        }
        #expect(border.targetWindowID == 501)
        #expect(border.frame == frameA)

        // 2. Switch focus to Window B
        manager.focusWindow(id: 502, frame: frameB, animated: false)
        #expect(border.targetWindowID == 502)
        #expect(border.frame == frameB)

        // 3. Verify Window A is completely decoupled:
        // Updating frame of Window A must be a no-op on the active border window
        let updatedFrameA = CGRect(x: 60, y: 60, width: 420, height: 320)
        manager.updateWindowFrame(id: 501, frame: updatedFrameA, animated: false)
        #expect(border.frame == frameB, "Border must remain at Window B's frame and ignore updates to unfocused Window A")

        // Updating frame of Window B must take effect
        let updatedFrameB = CGRect(x: 520, y: 170, width: 720, height: 520)
        manager.updateWindowFrame(id: 502, frame: updatedFrameB, animated: false)
        #expect(border.frame == updatedFrameB)

        manager.removeAllBorders()
    }

    // MARK: - 3. OrderOut on Focus Loss

    @Test("Single Border: Border window is ordered out when focus is lost")
    func testFocusLossOrdersOutBorderWindow() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)

        let frame = CGRect(x: 100, y: 100, width: 600, height: 400)
        manager.focusWindow(id: 701, frame: frame, animated: false)

        guard let border = manager.activeBorderWindow else {
            #expect(Bool(false), "Border must exist")
            return
        }
        #expect(border.isAttached == true)
        #expect(border.targetWindowID == 701)

        // 1. Explicit unfocusActiveWindow: window is ordered out
        manager.unfocusActiveWindow()
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(border.isAttached == false)
        #expect(border.targetWindowID == 0)
        #expect(border.isVisible == false, "Window must be ordered out when focus is lost")

        // 2. Re-acquire focus on another window
        manager.focusWindow(id: 702, frame: frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 702)
        #expect(border.isAttached == true)
        #expect(border.targetWindowID == 702)
        #expect(border.isVisible == true)

        // 3. Unfocus by window ID
        manager.unfocusWindow(id: 702)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(border.isAttached == false)
        #expect(border.isVisible == false, "Window must be ordered out when unfocused by ID")

        manager.removeAllBorders()
    }

    // MARK: - 4. Tabbed Containers Zero Background Surfaces

    @Test("Single Border: Tabbed containers guarantee zero border surfaces for inactive tabs")
    func testZeroBackgroundSurfacesInTabbedContainers() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)

        // Solved bounding rect for tabbed container
        let sharedTabBounds = CGRect(x: 0, y: 0, width: 960, height: 1080)
        let tab1: UInt32 = 801
        let tab2: UInt32 = 802
        let tab3: UInt32 = 803

        // Tab 1 is active: only tab 1 receives border
        manager.focusWindow(id: tab1, frame: sharedTabBounds, animated: false)
        guard let border = manager.activeBorderWindow else {
            #expect(Bool(false), "Border must exist")
            return
        }
        #expect(manager.currentlyFocusedWindowID == tab1)
        #expect(border.targetWindowID == tab1)

        // Switch to Tab 2: single border transfers to tab 2; tab 1 and tab 3 have ZERO borders
        manager.focusWindow(id: tab2, frame: sharedTabBounds, animated: false)
        #expect(manager.activeBorderWindow === border)
        #expect(manager.currentlyFocusedWindowID == tab2)
        #expect(border.targetWindowID == tab2)

        // Switch to Tab 3: single border transfers to tab 3; tab 1 and tab 2 have ZERO borders
        manager.focusWindow(id: tab3, frame: sharedTabBounds, animated: false)
        #expect(manager.activeBorderWindow === border)
        #expect(manager.currentlyFocusedWindowID == tab3)
        #expect(border.targetWindowID == tab3)

        manager.removeAllBorders()
    }

    // MARK: - 5. Legacy Multi-Border Elimination

    @Test("Single Border: Legacy persistent border calls with isFocused=false create zero surfaces")
    func testNoLegacyMultiBorderLeakage() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)

        let frame = CGRect(x: 100, y: 100, width: 400, height: 300)

        // Attempting to set an unfocused persistent border must be a complete no-op
        manager.setPersistentBorder(for: 901, frame: frame, isFocused: false)
        #expect(manager.activeBorderWindow == nil, "No border window should be created for unfocused persistent border")
        #expect(manager.currentlyFocusedWindowID == 0)

        // Focus 902
        manager.focusWindow(id: 902, frame: frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 902)

        // Attempting to set background border for 901 while 902 is focused
        manager.setPersistentBorder(for: 901, frame: frame, isFocused: false)
        #expect(manager.currentlyFocusedWindowID == 902)
        #expect(manager.activeBorderWindow?.targetWindowID == 902)

        // Removing a non-focused border is a safe no-op
        manager.removeBorder(for: 901)
        #expect(manager.currentlyFocusedWindowID == 902)
        #expect(manager.activeBorderWindow?.targetWindowID == 902)

        manager.removeAllBorders()
    }

    // MARK: - 6. Teardown and Disable Orders Out Window Cleanly

    @Test("Single Border: Toggling isEnabled orders out and closes the active border window")
    func testManagerTeardownAndDisableOrdersOutAllBorders() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)
        let frame = CGRect(x: 200, y: 200, width: 500, height: 400)

        manager.focusWindow(id: 950, frame: frame, animated: false)
        #expect(manager.activeBorderWindow != nil)
        #expect(manager.currentlyFocusedWindowID == 950)

        // Setting isEnabled = false must immediately invoke removeAllBorders()
        manager.isEnabled = false
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow == nil, "activeBorderWindow must be destroyed and nil")

        // Re-enabling does not spontaneously create a window
        manager.isEnabled = true
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow == nil)
    }

    // MARK: - 7. High-Volume Concurrent Focus Churn

    @Test("Single Border: Rapid concurrent focus churn maintains single window invariant on MainActor")
    func testRapidConcurrentFocusChurnInvariant() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)
        let initialFrame = CGRect(x: 0, y: 0, width: 400, height: 300)
        manager.focusWindow(id: 1, frame: initialFrame, animated: false)

        guard let border = manager.activeBorderWindow else {
            #expect(Bool(false), "Border window missing")
            return
        }

        // Rapidly churn focus 300 times
        for i in 1...300 {
            let wid = UInt32(1000 + i)
            let frame = CGRect(x: CGFloat(i % 50), y: CGFloat(i % 50), width: 400, height: 300)
            manager.focusWindow(id: wid, frame: frame, animated: false)

            #expect(manager.activeBorderWindow === border)
            #expect(manager.currentlyFocusedWindowID == wid)
            #expect(border.targetWindowID == wid)

            if i % 10 == 0 {
                manager.unfocusActiveWindow()
                #expect(manager.currentlyFocusedWindowID == 0)
                #expect(border.isVisible == false)
            }
        }

        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
    }
}
```

### 5.2 Independent Verification Command
To verify the test suite:
```bash
swift test --filter SingleBorderEnforcementTests
```
and the full baseline test suite:
```bash
swift test
```
