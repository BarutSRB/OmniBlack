# Progress — Worker Milestone M2 (Strict Single-Border Enforcement)

- Last visited: 2026-09-19T02:15:55Z
- Status: Milestone M2 implementation complete and verified

## Completed Steps
- Read DISPATCH.md and ORIGINAL_REQUEST.md
- Created BRIEFING.md and initialized workspace
- Investigated `HardwareBorderManager.swift`, `HardwareBorderView.swift`, and `omniblackd/main.swift`
- Implemented strict single-border lifecycle in `HardwareBorderManager.swift`:
  - Handled focus loss on `focusWindow(id: 0)` and `focusWindow(id: nil)` and bounds retrieval failure
  - Implemented `unfocusActiveWindow()` with `detach()` and `orderOut(nil)`, setting `currentlyFocusedWindowID = nil`
  - Added `didSet` observers on `borderWidth`, `rimWidth`, `activeColor`, `focusedColor`, and `cornerRadius` with dynamic clamping and live `activeBorderWindow` synchronization
  - Added `borderWidth` and `activeColor` computed properties to `HardwareBorderView` and `HardwareBorderWindow`
  - Added `Optional where Wrapped == UInt32` equality extension for seamless backwards and forwards compatibility
  - Removed vestigial `setPersistentBorder(for:frame:isFocused:)`
  - Updated `handleAppActivated` to call `unfocusActiveWindow()` when `pid <= 0`
- Cleaned up `Sources/omniblackd/main.swift`:
  - Removed `singleBorderOnly` from `CLIConfig`
  - Removed `--multi-border` flag from CLI parser and usage text
  - Updated `wm.onFocusChanged` to call `bm.focusWindow(id: wid)` when `wid != 0` and `bm.unfocusActiveWindow()` when `wid == 0`
  - Optimized `compositorLoop.onFrameCommitted` to perform direct `frames[wid]` dictionary lookup for the focused window
- Added comprehensive test suite in `Tests/OmniCoreTests/SingleBorderEnforcementTests.swift` covering:
  - Singleton instance reuse (`===` identity preserved across rapid focus churn)
  - Order out on focus loss (`focusWindow(id: 0)`, `focusWindow(id: nil)`, `unfocusActiveWindow()`, bounds failure)
  - Zero background surfaces (only 1 window created in WindowServer)
  - LiveWindowManager focus changed integration
  - Dynamic property observers and clamping behavior
  - Teardown and lazy re-allocation
- Verified:
  - `swift test`: 296/296 tests pass across 24 suites (100% pass)
  - `swift build --build-tests -Xswiftc -warnings-as-errors`: 0 warnings, 0 errors
  - `swift build -c release`: clean release build in 9.71s
