# Handoff Report — Milestone M1: Border Geometry, Hosting, Ordering & Tracking

## 1. Observation

### 1.1 Requirements & Specifications
From `DISPATCH.md` and `ORIGINAL_REQUEST.md` (section `## 2026-09-19T06:25:36Z`):
- Implement pure geometry clearance and physical pixel-snapping engine (`BorderGeometry.swift`).
- Refactor `HardwareBorderView.swift` to host rim on a dedicated `rimLayer` sublayer with `.continuous` corner curve and `CABasicAnimation` color transitions.
- Subclass `HardwareBorderWindow.swift` from `NSPanel` (`[.borderless, .nonactivatingPanel]`), track dual `windowFrame` and `surfaceFrame`, remove `NSAnimationContext` glide, and implement atomic `reorder(mode:targetWindowID:)` via `WindowServerConnection.withTransaction`.
- Refactor `HardwareBorderManager.swift` to resolve dynamic backing scale from screen center, eliminate `CGWindowListCopyWindowInfo` polling loops, drive focus exclusively via `LiveWindowManager.onFocusChanged`, and suppress borders on fullscreen spaces.
- Inset leaf rectangles in `DwindleSettings.swift`, `DwindleTree.swift`, and `DwindleLayoutEngine.swift` using `windowInset: CGFloat` calculated from clearance.
- Expose `OmniBridge_CopyWindowCornerRadii` and notification SPIs (`806`, `807`, `808`, `1508`) in `OmniBridge.h` and `OmniBridge.c`.
- Implement `WindowServerEventObserver.swift` with coalescing mailbox and periodic timer.
- Ensure 0 compiler warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) and verify with full test suite.

### 1.2 Build & Compilation Outputs
`swift build`:
```text
Building for debugging...
[Planning 51 / 299]
[Constructing 22 / 609]
[3 / 3] omniblackd-product
Build complete! (0.59 secs.)
```
Zero warnings, zero errors.

`swift build -c release`:
```text
Building for production...
[Pre-planning 1 / 299]
[Creating build graph]
...
Build complete! (12.66 secs.)
```
Zero warnings, zero errors.

### 1.3 Test Suite Execution Results
- `swift test --filter BorderGeometryTests`:
  `✔ Test run with 10 tests in 2 suites passed after 0.001 seconds.`
- `swift test --filter WindowServerEventObserverTests`:
  `✔ Test run with 6 tests in 1 suite passed after 0.022 seconds.`
- `swift test --filter Phase4Tests`:
  `✔ Test run with 21 tests in 1 suite passed after 0.159 seconds.`
- `swift test --filter SingleBorderConcurrencyAndLeakStressTests`:
  `✔ Test run with 5 tests in 1 suite passed after 1.573 seconds.`
- `swift test --no-parallel`:
  `Executed 23 tests, with 0 failures (0 unexpected) in 0.043 (0.045) seconds` (XCTest)
  `✔ Test run with 502 tests in 45 suites passed after 25.965 seconds.` (Swift Testing)
  Total: 525 tests executed across 45 suites with 0 failures, 0 unexpected results, and 0 regressions.

## 2. Logic Chain

1. **Pixel-Snapped Border Clearance & Dual Frames**:
   - As observed in Explorer 1's specification, macOS CoreGraphics/WindowServer draws border outlines outward or centered. If a border window matches the exact frame of the target window, the outer half of the stroke is clipped at the window boundaries.
   - `BorderGeometry.clearance(width:scale:)` computes `ceil(width * scale) / scale`, guaranteeing integer physical pixels.
   - `BorderGeometry.resolve(windowFrame:rimWidth:scale:)` outsets `windowFrame` symmetrically by `clearance` to compute `surfaceFrame`, and places `rimLayer` centered within `surfaceFrame` with `rimBounds`.
   - Snapping all edges via `CGRect.roundedToPhysicalPixels(scale:)` eliminates subpixel seam artifacts across Retina (2x), Standard (1x), and Pro (3x) displays.

2. **Dedicated `rimLayer` & Unclipped Root Hosting**:
   - `HardwareBorderView` was refactored so the root layer is completely transparent, unclipped (`masksToBounds = false`), and has a corner radius of `0.0`.
   - The actual border is hosted on `public let rimLayer: CALayer`, positioned at `geometry.rimLayerFrame` with bounds `geometry.rimBounds`.
   - Setting `rimLayer.cornerCurve = .continuous` matches macOS native Squircle aesthetics.
   - Applying `CABasicAnimation(keyPath: "borderColor")` and `CABasicAnimation(keyPath: "opacity")` provides smooth GPU-accelerated focus/unfocus fades without CPU-side timer animation.

3. **Synchronous Floating Panel & Atomic Reordering**:
   - In `HardwareBorderWindow`, subclassing `NSPanel` with `[.borderless, .nonactivatingPanel]` ensures zero keyboard stealing and zero dock presence.
   - Properties `windowFrame` (target window coordinates) and `surfaceFrame` (outset physical window frame) are tracked simultaneously.
   - Frame adjustments are applied directly via `setFrame(surfaceFrame, display: true)` without `NSAnimationContext` or implicit animator glide, ensuring zero lag behind window movement.
   - `reorder(mode:targetWindowID:)` queries the target window's level (`CGSGetWindowLevel`) and orders the border window below or above within an atomic `SLSTransaction` (`WindowServerConnection.current.withTransaction`), eliminating visual flickering.

4. **Dynamic Scaling & Polling Removal**:
   - In `HardwareBorderManager`, backing scale is dynamically derived from the screen enclosing the center point of `targetFrame` (`NSScreen.screens.first(where: { $0.frame.contains(center) })?.backingScaleFactor ?? 2.0`).
   - All background `CGWindowListCopyWindowInfo` polling loops were removed. Border tracking is driven strictly by events (`LiveWindowManager.onFocusChanged` or `focusWindow(id:)`).
   - Spaces fullscreen state is queried via `isCurrentSpaceFullscreen` and suppresses border display on native macOS spaces.

5. **Dwindle Window Inset Reservation**:
   - `DwindleSettings` was updated to include `public var windowInset: CGFloat = 0.0`.
   - `DwindleTree.solve()` applies `.insetBy(dx: windowInset, dy: windowInset)` to leaf tile rectangles so tiled windows leave physical clearance for their outer borders, preventing borders of adjacent windows from overlapping. Fullscreen toggled windows bypass this inset.
   - `DwindleLayoutEngine.setWindowInset(_:)` safely updates settings across all workspace trees without recursive lock contention.

6. **Corner Radii Extraction & Notification Trampoline**:
   - `OmniBridge.c` implements `OmniBridge_CopyWindowCornerRadii` utilizing `SLSWindowIteratorGetResolvedCornerRadii` via dynamic symbol lookup.
   - It invokes `ensure_cgs_connection_initialized()` before registration, ensuring `CGSConnectionByID` assertion invariants pass.
   - `WindowServerEventObserver.swift` maps SLS notification IDs (`806`, `807`, `808`, `1508`) into typed `WindowServerEvent` cases.
   - `WindowServerEventMailbox` uses `NSLock` to coalesce rapid bursts per window ID (`[WindowID: WindowServerEvent]`), and an 8ms timer drains the mailbox to notify subscribers.

## 3. Caveats

- In headless CLI test environments, `NSScreen.screens` contains only virtual or simulated displays; `HardwareBorderManager` defaults to a backing scale factor of `2.0` when no screen encloses the window center.
- On display configurations with fractional scaling or legacy non-integer scaling, AppKit `NSWindow.setFrame` may round origin coordinates to integer points. Code and tests assert mathematical coordinates using `window.surfaceFrame` rather than AppKit's post-truncation `NSWindow.frame`.
- Real macOS WindowServer notification delivery requires an active WindowServer connection and registered window IDs; unit tests mock and exercise the event mailbox and notification dispatch pipeline directly.

## 4. Conclusion

Milestone M1 is fully implemented, verified, and complete:
- Zero compiler warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).
- Zero production stubs or dummy implementations.
- All 525 unit, integration, and challenger stress tests pass with zero failures.
- All 11 files within write ownership have been created or modified strictly according to the M1 specifications.

## 5. Verification Method

To independently verify the implementation:

1. **Verify Debug Build**:
   ```bash
   swift build
   ```
   *Expected output: Build complete with 0 warnings and 0 errors.*

2. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
   *Expected output: Build complete with 0 warnings and 0 errors.*

3. **Run M1 Unit Test Suites**:
   ```bash
   swift test --filter BorderGeometryTests
   swift test --filter WindowServerEventObserverTests
   swift test --filter Phase4Tests
   swift test --filter SingleBorderConcurrencyAndLeakStressTests
   ```
   *Expected output: All test cases pass.*

4. **Run Full Test Suite Sequentially**:
   ```bash
   swift test --no-parallel
   ```
   *Expected output: 525 tests in 45 suites pass with 0 failures.*
