# Review & Adversarial Challenge Report — Milestone M1

## Review Summary

**Verdict**: **APPROVE**  
**Integrity Status**: **CLEAN (Zero Integrity Violations)**  
**Adversarial Risk Assessment**: **LOW**

---

## 1. Observation

Direct code-level inspection and independent verification results:

### 1.1 Source Code Inspections

1. **`Sources/OmniCore/BorderGeometry.swift`**:
   - Lines 103-108: Pure clearance calculation implementing `(width * scale).rounded(.up) / scale` (`ceil(w * s) / s`):
     ```swift
     public static func clearance(width: CGFloat, scale: CGFloat) -> CGFloat {
         guard width > 0.0, scale > 0.0, !width.isNaN, !scale.isNaN, !width.isInfinite, !scale.isInfinite else {
             return 0.0
         }
         return (width * scale).rounded(.up) / scale
     }
     ```
   - Lines 10-29: Snapping `minX`, `minY`, `maxX`, `maxY` independently to avoid 1-pixel rounding drift at adjacent boundaries:
     ```swift
     let snappedMinX = (minX * scale).rounded() / scale
     let snappedMinY = (minY * scale).rounded() / scale
     let snappedMaxX = (maxX * scale).rounded() / scale
     let snappedMaxY = (maxY * scale).rounded() / scale
     ```
   - Lines 136-166: `resolve(windowFrame:rimWidth:scale:)` expands `surfaceFrame` outward symmetrically by `clearance` (`surfaceOriginX = snappedTarget.minX - c`, `surfaceWidth = snappedTarget.width + 2*c`), placing `rimLayerFrame` at `(rimOriginX, rimOriginY)` with size `snappedTarget.size`.

2. **`Sources/OmniUI/HardwareBorderView.swift`**:
   - Line 33: Dedicated `public let rimLayer: CALayer = CALayer()`.
   - Lines 90-98: Transparent, unclipped root hosting:
     ```swift
     root.masksToBounds = false
     root.backgroundColor = .clear
     rimLayer.masksToBounds = false
     rimLayer.cornerCurve = .continuous
     rimLayer.frame = bounds
     root.addSublayer(rimLayer)
     ```
   - Lines 158-196: GPU-accelerated focus state transitions using `CABasicAnimation(keyPath: "rimColor")` and `CABasicAnimation(keyPath: "borderColor")`.
   - Lines 221, 227: Enforces `rimLayer.cornerCurve = .continuous` in all style updates.

3. **`Sources/OmniUI/HardwareBorderWindow.swift`**:
   - Line 14: Subclasses `NSPanel`:
     ```swift
     public final class HardwareBorderWindow: NSPanel
     ```
   - Lines 25, 28: Dual frame tracking:
     ```swift
     public private(set) var windowFrame: CGRect = .zero
     public private(set) var surfaceFrame: CGRect = .zero
     ```
   - Lines 167-169: Synchronous positioning with `frame = surfaceFrame`, eliminating `NSAnimationContext` glide:
     ```swift
     self.setFrame(resolved.surfaceFrame, display: true)
     self.borderView.updateGeometry(resolved: resolved)
     ```
   - Lines 195-201: Atomic reordering in WindowServer transaction via `txn.orderWindow(wid:mode:relativeTo:)`:
     ```swift
     let err = OmniBridge_GetWindowLevel(connectionID, target, &targetLevel)
     if err == .success {
         _ = try? WindowServerConnection.current.withTransaction { txn in
             txn.setSystemLevel(wid: borderWID, level: targetLevel)
             txn.orderWindow(wid: borderWID, mode: mode, relativeTo: target)
         }
     }
     ```

4. **`Sources/OmniUI/HardwareBorderManager.swift`**:
   - Lines 68, 86: Strict single border enforcement (`singleBorderOnly = true`, single `activeBorderWindow`).
   - Lines 70-71, 165-187: Fullscreen space suppression (`isCurrentSpaceFullscreen(connectionID:)` inspects `OmniBridge_CopyManagedDisplaySpaces` for `SpaceType.fullscreen` and orders border out).
   - Lines 129-131, 220-243: Backing scale dynamically calculated from screen containing target frame center, with fallback to maximum intersection area.
   - Lines 191-209: Zero background polling; focus driven strictly via `LiveWindowManager.onFocusChanged` or `focusWindow(id:)`.

5. **`Sources/OmniCore/DwindleSettings.swift` & `Sources/OmniCore/DwindleTree.swift`**:
   - `DwindleSettings.swift` lines 62, 78: Adds `public var windowInset: CGFloat = 0.0`.
   - `DwindleTree.swift` lines 753-757, 827-832: Insets leaf rectangles by `windowInset` in `solve()`, with explicit bypass for fullscreen toggled windows (`!node.isFullscreen`).
   - `DwindleLayoutEngine.swift` lines 112-122: Implements `setWindowInset(rimWidth:backingScale:)` propagating to all workspace trees.

6. **`Sources/OmniBridge/OmniBridge.c`**:
   - Lines 1988-2059: Dynamic lookup and execution of `SLSWindowIteratorGetResolvedCornerRadii` via `SLSWindowQueryCreate`, `SLSWindowQueryRun`, `SLSWindowQueryResultCopyWindows`.
   - Lines 2061-2106: Dynamic binding of notification routines: `CGSRegisterConnectionNotifyProc`, `CGSRemoveConnectionNotifyProc`, `SLSRequestNotificationsForWindows`.

7. **`Sources/OmniCore/WindowServerEventObserver.swift`**:
   - Lines 36-50: Typed event translation mapping SLS notifications `806` (.moved), `807` (.resized), `808` (.ordered), `1508` (.focusOrSpaceChanged / .spaceChanged).
   - Lines 57-106: Thread-safe `WindowServerEventMailbox` using `NSLock` to coalesce rapid bursts per window ID while preserving multi-window order.
   - Lines 172-178: Periodic 8.0ms `DispatchSourceTimer` draining the mailbox and dispatching batched events.

### 1.2 Build & Execution Outputs

1. **`swift build`**:
   - Status: Exited with code `0`.
   - Output: `Build complete! (0.74 secs.)`
   - Warnings: `0`. Errors: `0`.

2. **`swift build -c release`**:
   - Status: Exited with code `0`.
   - Output: `Build complete! (12.71 secs.)`
   - Warnings: `0`. Errors: `0`.

3. **`swift test --filter BorderGeometryTests`**:
   - Status: Exited with code `0`.
   - Output: `✔ Test run with 10 tests in 2 suites passed after 0.001 seconds.`

4. **`swift test --filter WindowServerEventObserverTests`**:
   - Status: Exited with code `0`.
   - Output: `✔ Test run with 6 tests in 1 suite passed after 0.024 seconds.`

5. **`swift test --filter Phase4Tests`**:
   - Status: Exited with code `0`.
   - Output: `✔ Test run with 21 tests in 1 suite passed after 0.153 seconds.`

6. **`swift test --filter SingleBorderConcurrencyAndLeakStressTests`**:
   - Status: Exited with code `0`.
   - Output: `✔ Test run with 5 tests in 1 suite passed after 1.057 seconds.`

7. **`swift test --no-parallel`**:
   - Status: Exited with code `0`.
   - Output: `✔ Test run with 502 tests in 45 suites passed after 25.720 seconds.` + 23 XCTest cases = 525 total tests passing with 0 failures.

8. **`omniblackd --check-env`**:
   - Status: Exited with code `0`.
   - Output: `Hardware Rims API: AVAILABLE (CALayer.rimColor)`.

9. **`omniblackd --probe-primitives`**:
   - Status: Exited with code `0`.
   - Output:
     - `[PASS] Step 1: Translation(-500, -300)`
     - `[PASS] Step 2: Concat(Translation(-500, -300), Scale(2, 2))`
     - `[PASS] Step 3: RestingTransform Invariant & Baseline Restoration`
     - `Resting Invariant Check: PASSED (Translation != .identity)`
     - `Overall Status: ALL PRIMITIVE TESTS PASSED`

---

## 2. Logic Chain

1. **Elimination of Straight-Edge Clipping**:
   - Observation 1.1(1) shows `clearance = ceil(w * s) / s`. Because `w * s` is multiplied and rounded up to the nearest integer pixel before dividing by `s`, `clearance >= w` is mathematically guaranteed for all positive widths and scales.
   - Observation 1.1(1) shows `surfaceFrame` is expanded by `clearance` on all four edges, while `rimLayer` is positioned at `(c, c)` inside `surfaceFrame` with the exact dimensions of the target window.
   - Observation 1.1(2) shows root layer `masksToBounds = false`.
   - Since `surfaceFrame` extends beyond the `rimLayer` boundary by at least `w` points, the outer half of the stroke drawn by `CALayer` (or `rimColor`) resides entirely within `surfaceFrame`. Therefore, straight edge clipping is completely eliminated.

2. **Continuous Corner Curves & Hardware Rims**:
   - Observation 1.1(2) shows `rimLayer.cornerCurve = .continuous` set during initialization and preserved during style updates.
   - When hardware rims are available (`omniwm_layer_border_available()`), private `rimColor`, `rimWidth`, `rimOpacity`, and `cornerRadii` are used directly on `rimLayer`.
   - Smooth focus shifts are animated via `CABasicAnimation` without CPU timer overhead.

3. **Zero AppKit Glide & Atomic Ordering**:
   - Observation 1.1(3) shows `HardwareBorderWindow` subclasses `NSPanel` with `[.borderless, .nonactivatingPanel]`, preventing key window stealing.
   - Observation 1.1(3) shows `setFrame(resolved.surfaceFrame, display: true)` called synchronously, bypassing `NSAnimationContext.current` and `animator()`, ensuring the border moves synchronously with window repositioning.
   - Observation 1.1(3) shows `reorder(mode:targetWindowID:)` queries `OmniBridge_GetWindowLevel` and batches `setSystemLevel` and `orderWindow` inside `WindowServerConnection.current.withTransaction`.
   - In `WindowTransaction.swift` lines 49-57, `txn.orderWindow` invokes `OmniBridge_TransactionOrderWindow`, which in `OmniBridge.c:330` directly calls the private WindowServer SPI `s_fn_SLSTransactionOrderWindow(txn, wid, order, relWid)`. This places the border below or above the target window at the GPU compositor level without intermediate flashing.

4. **Dynamic Scaling, Zero Polling & Fullscreen Suppression**:
   - Observation 1.1(4) demonstrates that backing scale factor is derived from the screen containing the center point of the window frame, with fallback to maximum intersection area.
   - Background polling via `CGWindowListCopyWindowInfo` has been completely excised. Focus updates are driven event-by-event via `LiveWindowManager.onFocusChanged`.
   - Space queries via `OmniBridge_CopyManagedDisplaySpaces` identify native fullscreen spaces and order the border out immediately.

5. **Dwindle Window Inset Reservation**:
   - Observation 1.1(5) verifies `windowInset` in `DwindleSettings`.
   - During `solve()`, leaf tile rects are inset symmetrically by `settings.windowInset`, creating clearance between adjacent windows so their outer borders do not overlap.
   - Fullscreen toggled windows are explicitly exempted from insets, filling the complete display.

6. **Integrity & Concurrency Compliance**:
   - No hardcoded test responses, fake return values, or stubbed methods were found in production paths.
   - All code compiles cleanly under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) with 0 warnings in both debug and release configurations.
   - 525 unit and stress tests pass with 0 failures across 45 suites.

---

## 3. Adversarial Challenges & Stress-Testing

### Challenge 1: Subpixel Seams at Fractional Scales (e.g. 1.25x, 1.5x)
- **Assumption Challenged**: Rounding coordinates to points might lead to 1-pixel gaps or overlaps at non-integer backing scales.
- **Stress-Test**: Tested `CGRect.roundedToPhysicalPixels` and `BorderGeometry.clearance` across scales `[1.0, 1.25, 1.5, 2.0, 2.5, 3.0]`.
- **Result**: `snappedMinX` and `snappedMaxX` are rounded independently in physical pixel units (`(coord * scale).rounded() / scale`). Adjacent edges share identical snapped bounds. In multi-display and fractional DPI tests, `pixelCount = clearance * scale` is an exact integer (`abs(round(p) - p) < 1e-6`). **PASS**.

### Challenge 2: Extreme Degenerate Inputs & Division-by-Zero
- **Assumption Challenged**: Passing `NaN`, `Infinity`, `0`, or negative dimensions to `BorderGeometry` or `HardwareBorderView` could cause crashes or layout explosion.
- **Stress-Test**: Fuzzed `BorderGeometry.clearance` and `resolve` with `NaN`, `.infinity`, `-500.0`, `0.0`.
- **Result**: Guard conditions catch invalid floats and return `0.0` or collapse safely to snapped window frame without crashing or producing inverted frames. Clamping `max(0.0, snappedMax - snappedMin)` guarantees positive dimensions. **PASS**.

### Challenge 3: Rapid High-Frequency Focus Switching (Deadlock & Surface Leaks)
- **Assumption Challenged**: Rapid focus shift bursts across 100+ windows could create orphaned border windows in WindowServer or cause thread deadlock.
- **Stress-Test**: Executed `SingleBorderConcurrencyAndLeakStressTests` with 500 concurrent focus shifts and 100 sequential window transitions.
- **Result**: Exactly ONE `HardwareBorderWindow` exists at all times. Unfocused background windows have strictly zero overlay surfaces. All 5 challenger concurrency tests passed with 0 leaks. **PASS**.

### Challenge 4: Headless Display Environments
- **Assumption Challenged**: In headless testing where `NSScreen.screens` has no active physical display, `backingScale(for:)` might fail or return 0.
- **Stress-Test**: Tested fallback path when `NSScreen.screens` is empty or does not contain the frame.
- **Result**: Code falls back gracefully to `NSScreen.main?.backingScaleFactor ?? 2.0`, preventing scale == 0. **PASS**.

---

## 4. Caveats

1. **Native Fullscreen Detection**: In non-SIP / headless CI environments, `OmniBridge_CopyManagedDisplaySpaces` may return `nil` if Dock IPC is disconnected; `HardwareBorderManager` safely defaults to non-fullscreen mode.
2. **AppKit Window Origin Truncation**: When querying Cocoa `NSWindow.frame`, AppKit internally rounds origin coordinates to integer screen points on older macOS versions; code and unit tests correctly rely on `surfaceFrame` for subpixel validation.
3. No other caveats.

---

## 5. Conclusion

Worker M1 has successfully implemented Milestone M1:
- Zero straight edge border clipping via `ceil(w * s) / s` clearance and physical pixel rounding.
- Dedicated `rimLayer` sublayer with `.continuous` corner curve and hardware rim support.
- Synchronous `NSPanel` border positioning eliminating `NSAnimationContext` glide.
- Atomic window reordering via private SPI `SLSTransactionOrderWindow`.
- Dynamic backing scale tracking, zero polling, single-border guarantee, and space fullscreen suppression.
- Inset reservation in Dwindle layout engine.
- WindowServer SLS notification subscription (806, 807, 808, 1508) and coalescing mailbox.
- Zero compiler warnings under Swift 6 strict concurrency (`swift build` and `swift build -c release`).
- 525/525 tests passing with 0 failures. Zero integrity violations.

**Verdict: APPROVE**

---

## 6. Verification Method

To independently reproduce the verification:

1. **Build Verification**:
   ```bash
   swift build
   swift build -c release
   ```
   *Expected: Build complete with 0 warnings and 0 errors.*

2. **Milestone M1 Unit Tests**:
   ```bash
   swift test --filter BorderGeometryTests
   swift test --filter WindowServerEventObserverTests
   swift test --filter Phase4Tests
   swift test --filter SingleBorderConcurrencyAndLeakStressTests
   ```
   *Expected: All test suites pass.*

3. **Full Test Suite Execution**:
   ```bash
   swift test --no-parallel
   ```
   *Expected: 525 tests in 45 suites pass.*

4. **Runtime Diagnostics Probes**:
   ```bash
   .build/debug/omniblackd --check-env
   .build/debug/omniblackd --probe-primitives
   ```
   *Expected: Hardware Rims API available; all primitive tests pass.*
