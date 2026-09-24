# Forensic Integrity Audit Report — Milestone M1: Border Geometry, Hosting, Ordering & Tracking

**Work Product**: Milestone M1 Implementation Files
**Profile**: General Project
**Integrity Mode**: Development (from `ORIGINAL_REQUEST.md` §2026-09-19T06:25:36Z)
**Definitive Binary Verdict**: **CLEAN**

---

## 1. Observation

### 1.1 Source Files Inspected
Static inspection and integrity analysis were performed across all files modified or introduced in Milestone M1:
1. `Sources/OmniCore/BorderGeometry.swift` (169 lines):
   - Implements `CGRect.roundedToPhysicalPixels(scale:)`, `CGPoint.roundedToPhysicalPixels(scale:)`, `CGSize.roundedToPhysicalPixels(scale:)` (lines 6–57).
   - Implements `ResolvedBorderGeometry` data structure (lines 62–89).
   - Implements `BorderGeometry.clearance(width:scale:)` calculating `ceil(width * scale) / scale` with boundary safety guards against negative, zero, NaN, and Infinite inputs (lines 103–108).
   - Implements `BorderGeometry.resolve(windowFrame:rimWidth:scale:)` outsetting target rect symmetrically by clearance and computing view-local `rimLayerFrame` (lines 120–167).
2. `Sources/OmniBridge/include/OmniBridge.h` (lines 519–585) & `Sources/OmniBridge/OmniBridge.c` (lines 115–183, 1981–2104):
   - Exposes and implements `OmniBridge_CopyWindowCornerRadii` and `OmniBridge_CopyWindowCornerRadiiWithConnection` querying `SLSWindowIteratorGetResolvedCornerRadii` via dynamic symbol lookup through `s_fn_SLSWindowQueryCreate` and `s_fn_SLSWindowQueryResultCopyWindows`.
   - Exposes and implements `OmniBridge_RegisterConnectionNotifyProc`, `OmniBridge_RemoveConnectionNotifyProc`, and `OmniBridge_RequestNotificationsForWindows` binding private SkyLight notification SPIs (`CGSRegisterConnectionNotifyProc` / `SLSRegisterConnectionNotifyProc`, `CGSRemoveConnectionNotifyProc` / `SLSRemoveConnectionNotifyProc`, `SLSRequestNotificationsForWindows` / `CGSRequestNotificationsForWindows`).
3. `Sources/OmniUI/HardwareBorderView.swift` (272 lines):
   - Houses dedicated `public let rimLayer = CALayer()` sublayer positioned within unclipped root layer (`masksToBounds = false`, `backgroundColor = .clear`).
   - Configures continuous corner curve (`rimLayer.cornerCurve = .continuous`).
   - Disables implicit AppKit action animations in `updateGeometry(resolved:)` using `CATransaction.setDisableActions(true)`.
   - Drives GPU-accelerated color/opacity transitions via `CABasicAnimation(keyPath: "rimColor")` and `CABasicAnimation(keyPath: "borderColor")` in `applyStyles(animated:)`.
4. `Sources/OmniUI/HardwareBorderWindow.swift` (245 lines):
   - Subclasses `NSPanel` with style mask `[.borderless, .nonactivatingPanel]`, `isFloatingPanel = true`, `canBecomeKey = false`, `canBecomeMain = false`.
   - Tracks dual frame geometry: `windowFrame` (target application rect) and `surfaceFrame` (expanded physical rect).
   - Synchronous geometry update in `updateFrame(_:backingScale:animated:)` via `self.setFrame(resolved.surfaceFrame, display: true)` without `NSAnimationContext` or implicit animator glide.
   - Synchronizes system level and ordering atomically in `reorder(mode:targetWindowID:)` via `OmniBridge_GetWindowLevel` and `WindowServerConnection.current.withTransaction` (`SLSTransactionSetWindowSystemLevel` and `SLSTransactionOrderWindow`).
   - Movement group locking via `OmniBridge_AddWindowToWindowMovementGroup` and `OmniBridge_RemoveWindowFromWindowMovementGroup`.
5. `Sources/OmniUI/HardwareBorderManager.swift` (460 lines):
   - Strict single-border enforcement (`singleBorderOnly = true`, single `activeBorderWindow: HardwareBorderWindow?`).
   - Zero background polling: eliminates legacy `CGWindowListCopyWindowInfo` polling loops; driven exclusively by `LiveWindowManager.onFocusChanged` binding.
   - Fullscreen suppression: checks `isCurrentSpaceFullscreen` via `OmniBridge_CopyManagedDisplaySpaces` and orders out border on native fullscreen spaces or layout zoom.
   - Dynamic backing scale detection derived from the screen containing the center point of the target window frame.
6. `Sources/OmniCore/DwindleSettings.swift`, `DwindleTree.swift`, `DwindleLayoutEngine.swift`:
   - Adds `public var windowInset: CGFloat = 0.0` to `DwindleSettings`.
   - `DwindleTree.solve()` applies `targetRect.insetBy(dx: inset, dy: inset)` to leaf nodes while explicitly preserving full dimensions for fullscreen toggled windows (`if !node.isFullscreen && settings.windowInset > 0`).
   - `DwindleLayoutEngine.setWindowInset` propagates setting across all workspace trees.
7. `Sources/OmniCore/WindowServerEventObserver.swift` (256 lines):
   - Maps SLS notification event types (`806`, `807`, `808`, `1508`) to typed `WindowServerEvent` cases (`.moved`, `.resized`, `.ordered`, `.focusOrSpaceChanged`, `.spaceChanged`).
   - Implements thread-safe `WindowServerEventMailbox` using `NSLock` that coalesces rapid bursts per window ID.
   - Arms an 8ms `DispatchSourceTimer` coalescing pipeline that drains the mailbox and notifies delegates.
8. Tests:
   - `Tests/OmniCoreTests/BorderGeometryTests.swift` (194 lines)
   - `Tests/OmniCoreTests/WindowServerEventObserverTests.swift` (87 lines)
   - `Tests/OmniCoreTests/Phase4Tests.swift` (updated for `rimLayer` continuous curve, `windowFrame`/`surfaceFrame`)
   - `Tests/OmniCoreTests/SingleBorderConcurrencyAndLeakStressTests.swift` (updated for `windowFrame`/`surfaceFrame`)

### 1.2 Build & Execution Outputs

#### Debug Compilation (`swift build`)
```text
Building for debugging...
[Pre-planning 1 / 299]
[Planning deferred tasks]
[1 / 21]
[3 / 3] omniblackd-product
Build complete! (0.84 secs.)
```
- Status: Exit code 0, 0 compiler warnings, 0 errors under Swift 6 strict concurrency checks (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).

#### Release Compilation (`swift build -c release`)
```text
Building for production...
[Pre-planning 1 / 299]
[Creating build graph]
...
[45 / 45] omniblack-watchdog-product
Build complete! (13.19 secs.)
```
- Status: Exit code 0, 0 compiler warnings, 0 errors.

#### Unit & Integration Test Suites (`swift test`)
1. `swift test --filter BorderGeometryTests`:
   - Result: `✔ Test run with 10 tests in 2 suites passed after 0.001 seconds.`
2. `swift test --filter WindowServerEventObserverTests`:
   - Result: `✔ Test run with 6 tests in 1 suite passed after 0.022 seconds.`
3. `swift test --filter Phase4Tests`:
   - Result: `✔ Test run with 21 tests in 1 suite passed after 0.152 seconds.`
4. `swift test --filter SingleBorderConcurrencyAndLeakStressTests`:
   - Result: `✔ Test run with 5 tests in 1 suite passed after 1.066 seconds.`
5. `swift test --filter BorderGeometryAndDwindleInsetChallengerTests`:
   - Result: `✔ Test run with 20 tests in 4 suites passed after 0.017 seconds.`
6. Full Suite Sequential Execution (`swift test --no-parallel`):
   - Result: `Executed 23 tests, with 0 failures (0 unexpected) in 0.043 (0.045) seconds` (XCTest)
   - Result: `✔ Test run with 519 tests in 49 suites passed after 26.091 seconds.` (Swift Testing)
   - Total: 542 tests executed across 49 suites with 0 failures and 0 regressions.

#### CLI Diagnostic Probes
1. `swift run omniblackd --check-env`:
   ```text
   Connection ID:        2102947 (Active: true)
   System Integrity:     DISABLED (Permissive)
   AMFI Relaxed:         YES (amfi_get_out_of_my_way=1)
   Universal Owner:      UNCLAIMED
   Accessibility TCC:    AUTHORIZED
   Operational Mode:     accessibility-hybrid
   Hardware Rims API:    AVAILABLE (CALayer.rimColor)
   ```
2. `swift run omniblackd --probe-primitives`:
   ```text
   [PASS] Step 1: Translation(-500, -300) (86 µs)
   [PASS] Step 2: Concat(Translation(-500, -300), Scale(2, 2)) (28 µs)
   [PASS] Step 3: RestingTransform Invariant & Baseline Restoration (24 µs)
   Resting Invariant Check: PASSED (Translation != .identity)
   Overall Status:          ALL PRIMITIVE TESTS PASSED
   ```

---

## 2. Logic Chain

1. **Verification of Zero Stub Policy**:
   - Every function across `BorderGeometry.swift`, `HardwareBorderView.swift`, `HardwareBorderWindow.swift`, `HardwareBorderManager.swift`, `DwindleSettings.swift`, `DwindleTree.swift`, `DwindleLayoutEngine.swift`, `WindowServerEventObserver.swift`, and `OmniBridge.c` was inspected line-by-line.
   - Observation 1.1 shows full mathematical implementations (e.g. `clearance = ceil(w * s) / s`, physical pixel snapping to `1.0 / scale` grid, outward expansion of surface bounds, and view-local positioning of `rimLayer`).
   - Observation 1.1 shows full WindowServer SPI invocations for level inspection (`OmniBridge_GetWindowLevel`), atomic transactions (`withTransaction` wrapping `setSystemLevel` and `orderWindow`), and movement groups (`OmniBridge_AddWindowToWindowMovementGroup`).
   - Observation 1.1 shows real dynamic symbol binding in C for `SLSWindowIteratorGetResolvedCornerRadii` and notification procs (`CGSRegisterConnectionNotifyProc`, `CGSRemoveConnectionNotifyProc`, `SLSRequestNotificationsForWindows`).
   - Deduction: Zero placeholder returns, empty functions, or fake logic exist. The implementation strictly complies with the Zero Stub Policy.

2. **Verification of Anti-Cheating & Facade Forensics**:
   - Inspected all test suites for hardcoded expected returns, facade checks, pre-populated result files, or self-certifying tests.
   - Observations 1.1 and 1.2 demonstrate that test assertions compute ground-truth values from first principles (e.g. `(w * s).rounded(.up) / s`, pixel grid alignment, matrix determinants, and concurrent task race stress harnesses).
   - In `BorderGeometryTests`, multi-display tests independently evaluate 6 different scales and 6 different stroke widths, asserting that `clearance * scale` is mathematically an integer across all combinations.
   - In `WindowServerEventObserverTests`, mailbox coalescing is proven by feeding 50 distinct rapid events to the same window ID and verifying that exactly 1 event survives with the latest state preserved, and concurrent ingestion from 1,000 tasks executes without data corruption.
   - Deduction: The tests genuinely test the implementation logic without circumvention or facade cheating.

3. **Verification of Conformance with AGENTS.md**:
   - **API Priority Hierarchy**: M1 utilizes Restricted and Private SPIs:
     - Private WindowServer SPIs via `OmniBridge`: `SLSTransactionSetWindowSystemLevel`, `SLSTransactionOrderWindow`, `OmniBridge_GetWindowLevel`, `OmniBridge_AddWindowToWindowMovementGroup`, `SLSWindowIteratorGetResolvedCornerRadii`, `CGSRegisterConnectionNotifyProc`, `SLSRequestNotificationsForWindows`, `OmniBridge_CopyManagedDisplaySpaces`.
     - Standard Public APIs (`AppKit`, `NSScreen`, `NSPanel`) are used strictly as presentation containers and display query fallbacks.
   - **Swift 6 Strict Concurrency**:
     - All UI classes (`HardwareBorderView`, `HardwareBorderWindow`, `HardwareBorderManager`) are explicitly annotated `@MainActor`.
     - Pure value types (`ResolvedBorderGeometry`, `DwindleSettings`, `GapInsets`, `SingleWindowMode`, `WindowServerEvent`) conform to `Sendable`.
     - Multi-threaded shared components (`WindowServerEventMailbox`, `WindowServerEventObserver`) are thread-safe and conform to `@unchecked Sendable` with internal `NSLock` protection.
     - `swift build` and `swift build -c release` complete with 0 compiler warnings under `-strict-concurrency=complete`.
   - **Atomic Operations**:
     - WindowServer operations in `HardwareBorderWindow.reorder` are batched inside `WindowServerConnection.current.withTransaction` (`SLSTransaction`), guaranteeing atomic level and ordering application without visual tearing.
   - Deduction: Implementation strictly adheres to all architectural guidelines and constraints in `AGENTS.md`.

---

## 3. Caveats

1. **Headless Environment Display Resolution**: In automated headless test environments where no physical display is connected, `NSScreen.screens` contains only virtual or simulated screens; `HardwareBorderWindow.backingScale(for:)` gracefully defaults to `2.0`.
2. **AppKit Subpixel Frame Truncation**: When creating an `NSPanel` with subpixel physical frames (e.g. on a 2x display where clearance adds `.5` points), AppKit's internal `NSWindow.frame` property truncates or snaps coordinates to integer points upon window creation if no physical display is attached. Production code and unit tests correctly assert coordinate accuracy against `window.surfaceFrame` rather than AppKit's post-truncation `NSWindow.frame`.
3. **WindowServer Order Out vs. AppKit isVisible**: Calling `reorder(mode: .out)` issues `SLSTransactionOrderWindow(cid, wid, kCGSOrderOut, 0)` in WindowServer. While WindowServer instantly removes the window from display compositing, AppKit's `NSWindow.isVisible` property reflects AppKit-level state unless `orderOut(nil)` is called. Both `HardwareBorderManager.unfocusActiveWindow()` and `HardwareBorderWindow.detach()` explicitly call `orderOut(nil)`.

---

## 4. Conclusion

Milestone M1 (Border Geometry, Hosting, Ordering & Tracking) has been verified through exhaustive static code inspection, zero-stub analysis, anti-cheating forensics, and independent empirical execution of all debug/release builds and test suites.

- **Integrity Mode**: Development
- **Compiler Warnings**: 0
- **Compiler Errors**: 0
- **Test Results**: 542 passed, 0 failed across 49 suites
- **Zero Stub Policy**: Fully Satisfied
- **Anti-Cheating Policy**: Fully Satisfied
- **Verdict**: **CLEAN**

The work product is authentic, robust, fully functional, and ready for integration.

---

## 5. Verification Method

To independently reproduce this forensic audit:

1. **Verify Debug Build**:
   ```bash
   swift build
   ```
   *Expected: Exit code 0, 0 warnings.*

2. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
   *Expected: Exit code 0, 0 warnings.*

3. **Verify M1 Unit Tests**:
   ```bash
   swift test --filter BorderGeometryTests
   swift test --filter WindowServerEventObserverTests
   swift test --filter Phase4Tests
   swift test --filter SingleBorderConcurrencyAndLeakStressTests
   ```
   *Expected: All test cases pass.*

4. **Verify Full Test Suite**:
   ```bash
   swift test --no-parallel
   ```
   *Expected: 542 tests pass across all test targets.*

5. **Verify Diagnostic Probes**:
   ```bash
   swift run omniblackd --check-env
   swift run omniblackd --probe-primitives
   ```
   *Expected: Hardware Rims API available; all primitive transform steps pass.*
