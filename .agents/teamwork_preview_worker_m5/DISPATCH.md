# Task Assignment: teamwork_preview_worker_m5

## Identity
- Archetype: teamwork_preview_worker
- Role: Production Mission Control Overview Integration Worker
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m5/
- Project Root: /Users/barut/OmniBlack

## Authoritative User Request & Explorer Plans
Read:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically ## 2026-09-18T10:20:57Z)
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m5_1/overview_grid_plan.md`
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m5_2/interactive_selection_plan.md`
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m5_3/gesture_and_tests_plan.md`

## MANDATORY INTEGRITY WARNING
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A forensic auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Write Ownership
You own and have exclusive write permission to:
- `Sources/OmniCore/OverviewLayoutEngine.swift` (Extend with public queries, hit-testing, spatial navigation, and dynamic grid scaling for N >= 1)
- `Sources/OmniCore/LiveWindowManager.swift` (Extend with `getAllManagedWindows`, `syncToOverview`, and `activateSelectedWindow`)
- `Sources/omniblackd/main.swift` (Eliminate static 4-dummy-window mock and exit(0), wire live overview with gestures and hotkeys)
- `Tests/OmniCoreTests/OverviewLayoutEngineTests.swift` (Comprehensive test suite)

## Implementation Objectives
1. **`Sources/OmniCore/OverviewLayoutEngine.swift`**:
   - Ensure grid solver dynamically handles any window count $N \in [0, 32+]$ with adaptive row/column distribution and non-overlapping frames.
   - Implement Quartz display coordinate hit-testing: `public func selectWindow(at point: CGPoint) -> CGWindowID?`.
   - Implement keyboard spatial navigation: `public func navigateSelection(direction: MoveDirection) -> CGWindowID?`.
   - Add public query methods: `closedFrame(for:)`, `openFrame(for:)`, `windowItem(for:)`, `allWindows`, `windowCount`, `registeredWindowIDs`.
   - Implement bulk population: `public func populate(windows: [ManagedWindow], in containerRect: CGRect)`.
2. **`Sources/OmniCore/LiveWindowManager.swift`**:
   - Implement `getAllManagedWindows() -> [ManagedWindow]` attaching up-to-date resting frames.
   - Implement `syncToOverview(engine: OverviewLayoutEngine, displayID: CGDirectDisplayID)` under lock.
   - Implement `activateSelectedWindow(wid: CGWindowID)`: atomically order window front via WindowServer transaction, activate application via `NSRunningApplication`, and restore other windows.
3. **`Sources/omniblackd/main.swift`**:
   - Eliminate lines 298–333 (static 4-fake-window demo and `exit(0)`).
   - Reorder initialization so `LiveWindowManager` discovers real on-screen windows.
   - Connect `OverviewLayoutEngine` to live managed windows.
   - Wire vertical multi-touch swipes from `MultiTouchGestureEngine` (swipe up to enter, swipe down to dismiss, continuous interpolation, release flick handoff).
   - Wire global hotkey toggles (`cmd+alt+space`, `cmd+alt+o`) and Escape dismissal.
4. **Comprehensive Test Suite in `Tests/OmniCoreTests/OverviewLayoutEngineTests.swift`**:
   - Dynamic grid solver verification for $N \in [0, 1, 2, 3, 4, 7, 16, 32]$ proving 0 pairwise overlaps.
   - Aspect ratio diversity tests.
   - Quartz coordinate hit-testing and spatial navigation tests.
   - Round-trip frame restoration tests ($|\Delta| < 10^{-3}$ pt).
   - Continuous gesture progress interpolation and velocity continuity tests.
5. **Verification**:
   - Run `swift build` and `swift build -c release` — must compile with 0 warnings under Swift 6 strict concurrency.
   - Run `swift test` and `swift test --sanitize=address` — 100% tests must pass with 0 memory errors or leaks.
6. Deliver full handoff report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m5/handoff.md`.

## 2026-09-18T12:40:41Z
Received dispatch to implement Milestone 5 (Requirement R4: Production Mission Control Overview Integration with Live Windows).
Executing role: teamwork_preview_worker_m5 (implementer, qa, specialist).
Target files:
- Sources/OmniCore/OverviewLayoutEngine.swift
- Sources/OmniCore/LiveWindowManager.swift
- Sources/omniblackd/main.swift
- Tests/OmniCoreTests/OverviewLayoutEngineTests.swift

## 2026-09-19T03:42:43Z
Received dispatch to implement Milestone R5: Restricted WindowServer Hardware Downscaling Transforms & Floating Window Transform Reset.
Implement:
1. In Sources/OmniCore/LiveWindowManager.swift:
   - In `toggleFloating(windowID:)` (around line 1080-1115): when `newFloating == true`, atomically reset the window's hardware transform to `.identity` so floating windows render unscaled:
     ```swift
     if newFloating && connection.isActive {
         _ = try? connection.withTransaction(synchronous: false) { txn in
             txn.setTransform(wid: wid, transform: .identity)
         }
     }
     ```
   - Verify that `applyPhysicalFrame` and `applyLayoutToDisplay` use `setTile(wid:targetBounds:physicalSize:)` with `physicalSize(for: wid)` correctly.
2. In Sources/OmniCore/CompositorAnimationLoop.swift:
   - Verify that `step(dt:)` invokes `txn.setTile(wid: wid, targetBounds: rect, physicalSize: physSize)` using `cachedSizes[wid] ?? provider?(wid)`.
3. In Tests/OmniCoreTests/HardwareDownscaleIntegrationTests.swift:
   - Implement the comprehensive test suite designed by Explorer 3 and Explorer 2:
     - Test 1: Oversized window scale calculation and target bounds locking in setTile.
     - Test 2: Asymmetric constraints (width-only or height-only downscaling preserving 1.0 on unconstrained axis).
     - Test 3: Clamping of degenerate/zero/negative dimensions with max(0.001, ...) guaranteeing non-singular matrix.
     - Test 4: Identity transform restoration when window physical size fits within target bounds.
     - Test 5: Identity transform reset when window is toggled to floating in LiveWindowManager.
     - Test 6: CompositorAnimationLoop step execution with physicalSizeProvider and 120Hz display link simulation.
4. Verify by running:
   - swift test --filter HardwareDownscaleIntegrationTests
   - swift test --filter HotkeyAndDownscaleTests
   - swift test
   - swift build --build-tests -Xswiftc -warnings-as-errors
   - swift build -c release
5. Write handoff report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m5/handoff.md and report back via send_message.
