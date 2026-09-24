# Handoff Report: Niri Infinite Horizontal Scrolling Ribbon Engine (Requirement R2)

## 1. Observation
- **Upstream Niri (`/Users/barut/OmniWM/Refrences/niri`)**:
  - `src/layout/scrolling.rs:166-243`: Defines `Column<W>`, `ColumnWidth` (`Proportion(f64)`, `Fixed(f64)`), `ColumnDisplay` (`Normal`, `Tabbed`), `view_offset: ViewOffset`.
  - `src/layout/scrolling.rs:580-750`: Computes viewport positioning via `compute_new_view_offset_fit` and `compute_new_view_offset_centered` according to `CenterFocusedColumn` policy (`Always`, `OnOverflow`, `Never`).
  - `src/layout/scrolling.rs:1795-2060`: Dynamic window consumption and expulsion. `consume_or_expel_window_left/right` branches on `col.tiles.len() == 1`: if 1 window, consumes it into adjacent column; if $>1$ windows, expels active window into a new column.
  - `src/layout/scrolling.rs:3100-3300`: `view_offset_gesture_update` scales normalized trackpad displacement by `working_area.size.w / VIEW_GESTURE_WORKING_AREA_MOVEMENT` (1200pt). On gesture end, projects momentum resting position, finds nearest column snap point, and launches spring animation.
  - `niri-config/src/layout.rs:37-41`: Preset column widths default to `[1/3, 1/2, 2/3, 1/1]`.
- **OmniRust1 Reference (`/Users/barut/OmniWM/OmniRust1`)**:
  - `crates/omniwm-core/src/layout/niri.rs:98-398`: `NiriAxisSolver` implements a pure mathematical 2-pass constraint solver distributing column height among windows respecting minimum and maximum constraints.
  - `crates/omniwm-core/src/layout/niri.rs:470-575`: Arena-indexed `NiriWorkspaceRibbon` tracking `columns`, `token_to_window`, and `window_to_column`.
- **Current OmniBlack (`/Users/barut/OmniBlack`)**:
  - `Sources/OmniCore/DwindleTree.swift:69-82` and `DwindleNode.swift:69-82`: `tabbedWindows: [WindowInfo]` and `activeTabIndex` handle tabbed containers.
  - `Sources/OmniCore/DwindleLayoutEngine.swift:409-432`: Tabbed window frames share the same solved bounding rect. In `applyLayout`, active tab is ordered `.above` with alpha `1.0`; inactive tabs are ordered `.below` with alpha `0.0`.
  - `Sources/OmniCore/HardwareTouchListener.swift:150-248`: Reads contact frames from `MultitouchSupport.framework` via `OmniBridge_CreateTouchListener` (`MTRegisterContactFrameCallbackWithRefcon`), computing centroid displacement and velocity with exponential moving average (EMA $\alpha = 0.7$).
  - `Sources/OmniCore/CompositorAnimationLoop.swift:253-330`: Driven by hardware display link (120Hz ProMotion), batching window transforms (`SLSTransactionSetWindowTransform`) and active border transforms in lockstep within atomic `SLSTransaction`.
  - `Sources/OmniCore/LiveWindowManager.swift:362`: Hardcoded to `public let engine: DwindleLayoutEngine`.

## 2. Logic Chain
1. The Niri horizontal ribbon layout is fundamentally an array of vertical columns offset by a horizontal scalar `view_offset`.
2. Windows in each column are stacked vertically in `.normal` mode (solved via `NiriAxisSolver`) or stacked atop each other in `.tabbed` mode.
3. In macOS WindowServer, window positioning during animations and gestures is ideally expressed as hardware affine transforms (`SLSTransactionSetWindowTransform`) rather than immediate resting frame writes, preventing AppKit layout thrashing and beachball timeouts.
4. Therefore, ribbon scrolling can be driven continuously at 120Hz by updating `view_offset` on trackpad deltas, translating all visible columns horizontally in `CompositorAnimationLoop.step(dt)` via atomic `SLSTransaction`.
5. Consumption and expulsion manipulate the column array by moving window nodes between columns or instantiating new columns, which immediately recomputes column X coordinates and triggers a smooth spring transition to the new active column.
6. Tabbed column mode maps 1:1 to OmniBlack's existing `WindowOrderMode.above` and `WindowOrderMode.below` alpha-masked stacking proven in `DwindleLayoutEngine`.

## 3. Caveats
- **Gesture Routing**: 2-finger horizontal swipes are standard within web browsers and code editors for content scrolling. Allocating 3-finger horizontal swipes to ribbon navigation prevents conflicts with application content scrolling.
- **Multi-Display Alignment**: Each display's ribbon must be tracked independently in display-local coordinates with its own `viewOffset` to prevent scrolling on one monitor from affecting another.

## 4. Conclusion
Requirement R2 is fully feasible and architecturally mapped out for direct implementation in `Sources/OmniCore/`. The design includes:
1. `NiriLayoutEngine.swift`, `NiriRibbon.swift`, `NiriColumn.swift`, `NiriWindowNode.swift`, and `NiriAxisSolver.swift`.
2. Dynamic consumption/expulsion and preset width cycling (`[1/3, 1/2, 2/3, 1/1]`).
3. 120Hz continuous trackpad gesture scrolling via `RibbonSwipeCoordinator` and `CompositorAnimationLoop`.
4. Decoupling `LiveWindowManager` to support `.niri` mode alongside `.dwindle`.

## 5. Verification Method
1. Build verification: `swift build` and `swift build -c release` with zero warnings under Swift 6 mode.
2. Unit tests in `Tests/OmniCoreTests/`:
   - `NiriAxisSolverTests`: verifying 2-pass vertical constraint solving and minimum-span backstops.
   - `NiriRibbonTests`: column creation, width preset cycling (1/3, 1/2, 2/3, 1/1), viewport centering modes (`always`, `onOverflow`, `never`), window consumption into and expulsion from columns, and tabbed mode cycling.
   - `RibbonSwipeCoordinatorTests`: 1:1 displacement tracking, boundary rubber-banding, flick velocity momentum projection, and spring snapping to column boundaries.
3. Invalidation condition: Any reliance on public `AXUIElement` mutations for window movement or sizing during tiling/ribbon navigation invalidates compliance with the API selection hierarchy.
