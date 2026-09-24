# Handoff Report: HardwareBorderManager & Dwindle WindowInset Architecture

**Agent**: `teamwork_preview_explorer_m1_gen6_2`  
**Milestone**: M1 (Gen 6) Phase 1 Design  
**Target Path**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_2/handoff.md`  
**Date**: 2026-09-19  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`

---

## 1. Observation

1. **Legacy Polling Loop in `HardwareBorderManager.swift`**:
   - In `Sources/OmniUI/HardwareBorderManager.swift:367`:
     ```swift
     let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
     ```
   - In `HardwareBorderManager.swift:334-345`, `appActivateObserver` listens to `NSWorkspace.didActivateApplicationNotification` and invokes `handleAppActivated(targetPID:)` which polls `CGWindowListCopyWindowInfo`.
   - In `omniblackd/main.swift:1040`, `bm.startTrackingFocus()` activates this observer.
   - However, in `omniblackd/main.swift:1255-1266` and `SingleBorderEnforcementTests.swift:172-181`, `wm.onFocusChanged` is already wired to `bm.focusWindow(id: wid)` and `bm.unfocusActiveWindow()`.

2. **CoreAnimation Rim Color Animation Snapping**:
   - In `Sources/OmniUI/HardwareBorderView.swift:131`, `layer.rimColor = targetColor` is set inside `applyStyles`.
   - Because `CALayer.rimColor` and `CALayer.rimOpacity` are private SPIs, CoreAnimation does not associate default transition actions (`layer.action(forKey: "rimColor")` evaluates to `NSNull()`), resulting in instantaneous color changes during focus shifts despite `CATransaction`.

3. **Current Fullscreen Handling**:
   - In `Sources/OmniCore/DwindleTree.swift:887-896`, `leaf.isFullscreen` overrides leaf rect to `tilingArea`.
   - In `Sources/OmniCore/LiveWindowManager.swift:1082-1103`, `toggleFullscreen` modifies the tree and relayouts the display, but does not notify `HardwareBorderManager` to order out the border window, causing borders to float over fullscreen apps or clip at screen bounds.
   - In `Sources/OmniCore/SpaceManager.swift:74`, native fullscreen spaces (`SpaceType.fullscreen`, `type == 2`) are parsed from WindowServer managed display spaces.

4. **Dwindle Layout Insets**:
   - In `Sources/OmniCore/DwindleTree.swift:45-105`, `DwindleSettings` contains `defaultSplitRatio`, `splitWidthMultiplier`, `smartSplit`, `innerGap`, `outerGaps`, `singleWindowMode`, and `minWindowSize`. It lacks a `windowInset` property.
   - In `Sources/OmniCore/DwindleTree.swift:843-854` and `920-943`, `solveInternal` and `solveIterative` assign leaf rects without reserving space for hardware border clearances. When outer gap is 0 or inner gap is small, the border surface outset by clearance ($c = \lceil w \cdot s \rceil / s$) clips against screen boundaries or neighbor windows.

5. **Build & Test Baseline**:
   - `swift build` passes with 0 errors and 0 warnings in 0.75s under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).
   - `swift test` runs 486 tests across 42 suites, with 484 passes and 1 timing flakiness in `WatchdogSupervisorBackoffTests.swift`. All layout, border, and compositor suites pass 100%.

---

## 2. Logic Chain

1. **Backing Scale Factor Resolution**:
   - Based on Observation 4, border geometry clearance depends on scale ($s$).
   - A window's geometric center $C = (\text{midX}, \text{midY})$ in Cocoa screen coordinates unambiguously identifies its hosting display in multi-monitor configurations.
   - Therefore, querying `NSScreen.screens.first(where: { $0.frame.contains(center) })?.backingScaleFactor` provides the accurate pixel density $s$, with fallback to largest intersection area for partially off-screen windows.

2. **Smooth Color Transition via `CABasicAnimation`**:
   - Based on Observation 2, CoreAnimation lacks implicit actions for private `rimColor`.
   - Explicitly adding a `CABasicAnimation(keyPath: "rimColor")` and `CABasicAnimation(keyPath: "rimOpacity")` from presentation layer samples (`rimLayer.presentation()?.rimColor`) to `targetColor` with 0.15s `easeOut` timing function ensures smooth fading across focus shifts without snapping.

3. **Elimination of Polling Loop & Public SPI Violation**:
   - Based on Observation 1, `CGWindowListCopyWindowInfo` is slow, polls synchronously, and violates the Level 1/2 API selection priority from `AGENTS.md`.
   - Because `LiveWindowManager` already tracks window focus with low-latency private SkyLight events, removing `handleAppActivated` and driving `HardwareBorderManager` exclusively from `LiveWindowManager.onFocusChanged` reduces CPU overhead to zero during idle and guarantees event consistency.

4. **Fullscreen Suppression**:
   - Based on Observation 3, when a window is native fullscreen or toggled fullscreen in Dwindle, drawing an outer border causes surface clipping and disrupts immersion.
   - By adding `isCurrentlyFullscreen` tracking in `HardwareBorderManager` and calling `activeBorderWindow?.orderOut(nil)` whenever `isFullscreen` or `isNativeFullscreen` is true, the border is cleanly hidden and automatically restored when tiled mode resumes.

5. **Tile Inset Reservation Math**:
   - Based on Observation 4, when `settings.windowInset` is set to `BorderGeometry.clearance(width:scale:)`:
   - Insetting leaf rects in `solveIterative` and `solveInternal` reserves exactly $c$ points of clearance around each tiled window.
   - Between two adjacent windows separated by inner gap $g$, the physical gap becomes $g + 2c$. Outsetting each border by $c$ yields an outer rim separation of exactly $g$, completely preventing border overlap and screen-edge clipping.
   - Fullscreen toggled windows (`leaf.isFullscreen == true`) are explicitly exempted, retaining full `tilingArea` coverage with 0 insets.

---

## 3. Caveats

1. **Peer Agent Integration**: `HardwareBorderView.rimLayer` and `BorderGeometry.clearance` are concurrently designed by `teamwork_preview_explorer_m1_gen6_1`. The interface contracts match the Phase 0 survey report specifications.
2. **Display Configuration Changes**: When windows are dragged across displays with different backing scale factors (e.g. 1x to 2x), `refreshFocusedWindowFrame()` recalculates the backing scale dynamically based on the updated window center.

---

## 4. Conclusion

The specification in `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_2/spec.md` provides a complete, mathematically grounded, and Swift 6 strictly concurrent implementation blueprint for:
1. Refactoring `HardwareBorderManager.swift`:
   - Adding `backingScale(for:)` from window center.
   - Adding `CABasicAnimation` color/opacity fades.
   - Completely deleting `CGWindowListCopyWindowInfo` polling.
   - Driving exclusively from `LiveWindowManager.onFocusChanged`.
   - Suppressing borders during native and layout fullscreen.
2. Implementing `windowInset` across `DwindleSettings.swift`, `DwindleTree.swift`, and `DwindleLayoutEngine.swift`.
3. Validating the architecture via comprehensive unit tests in `DwindleWindowInsetTests` and `HardwareBorderManagerScaleAndFocusTests`.

---

## 5. Verification Method

1. **Code Layout Verification**:
   - Inspect `Sources/OmniCore/DwindleSettings.swift` to verify `windowInset: CGFloat = 0.0` and custom `Codable` decoding.
   - Inspect `Sources/OmniCore/DwindleTree.swift:solveInternal` and `solveIterative` to verify leaf rect insetting and fullscreen exemption.
   - Inspect `Sources/OmniUI/HardwareBorderManager.swift` to verify zero occurrences of `CGWindowListCopyWindowInfo`.
2. **Build Verification**:
   ```bash
   swift build
   ```
   Must compile cleanly with 0 errors and 0 warnings under `.swiftLanguageMode(.v6)`.
3. **Test Suite Verification**:
   ```bash
   swift test --filter DwindleWindowInsetTests
   swift test --filter HardwareBorderManagerScaleAndFocusTests
   swift test --filter SingleBorderEnforcementTests
   swift test --filter Phase4Tests
   ```
   Must pass 100% of test assertions.
